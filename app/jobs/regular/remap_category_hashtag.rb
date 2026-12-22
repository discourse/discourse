# frozen_string_literal: true

module Jobs
  class RemapCategoryHashtag < ::Jobs::Base
    sidekiq_options queue: "low"
    cluster_concurrency 1

    def execute(args)
      return if args[:category_id].blank?
      category = category_from(args)
      return if category.blank?

      old_ref = args[:old_ref].presence
      new_ref = category&.slug_ref.presence || args[:new_ref].presence
      return if old_ref.blank? || new_ref.blank? || old_ref == new_ref

      posts_matching(old_ref, category.id).find_each do |post|
        update_post(post, category, old_ref, new_ref)
      end
    end

    private

    def category_from(args)
      Category.find_by(id: args[:category_id])
    end

    def posts_matching(old_ref, category_id)
      posts =
        Post
          .where.not(cook_method: Post.cook_methods[:raw_html])
          .joins(:topic)
          .where("topics.deleted_at IS NULL")
          .where("posts.raw ~* ?", "(?n)#{raw_hashtag_pattern(old_ref)}")

      # More accurate way to find matching hashtags than looking
      # at raw since we can have tags/chat channels with the same
      # hashtag ref
      if category_id.present?
        posts =
          posts.where(
            "posts.cooked LIKE ? AND posts.cooked LIKE ?",
            '%data-type="category"%',
            "%data-id=\"#{category_id}\"%",
          )
      end

      posts
    end

    def update_post(post, category, old_ref, new_ref)
      return if !cooked_owns_ref?(post.cooked, category.id, old_ref)
      return if !resolves_for_post?(post, category.id, new_ref)

      new_raw = post.raw.gsub(raw_hashtag_regex(old_ref), "##{new_ref}")
      return if new_raw == post.raw

      post.revise(Discourse.system_user, { raw: new_raw }, bypass_bump: true, skip_revision: true)
    rescue => err
      Discourse.warn_exception(
        err,
        message:
          "Failed to remap category hashtag #{old_ref} to #{new_ref} for category ID #{category.id} in post ID #{post.id}",
      )
    end

    def cooked_owns_ref?(cooked, category_id, old_ref)
      return false if cooked.blank?

      target_ref = old_ref.downcase
      matching =
        Nokogiri::HTML5
          .fragment(cooked)
          .css("a.hashtag-cooked, span.hashtag-raw")
          .select do |node|
            ref = node["data-ref"] || node["data-slug"] || node.text.strip.delete_prefix("#")
            ref.downcase == target_ref
          end

      matching.any? &&
        matching.all? do |node|
          node["data-type"] == "category" && node["data-id"].to_s == category_id.to_s
        end
    end

    def resolves_for_post?(post, category_id, new_ref)
      options = {
        cook_method: post.cook_method,
        user_id: post.last_editor_id,
        hashtag_user_ids: [
          post.user_id,
          post.last_editor_id,
          *post.post_revisions.pluck(:user_id),
          *post.system_message_recipient_ids,
        ].compact,
        topic_id: post.topic_id,
        post_id: post.id,
      }

      cooked = PrettyText.cook("##{new_ref}", options)
      anchor = Nokogiri::HTML5.fragment(cooked).at_css("a.hashtag-cooked")
      anchor.present? && anchor["data-type"] == "category" &&
        anchor["data-id"].to_s == category_id.to_s
    end

    def raw_hashtag_pattern(ref)
      "(?<![:\\w])##{Regexp.escape(ref)}(?![\\w:-])"
    end

    def raw_hashtag_regex(ref)
      /(?<![:\w])##{Regexp.escape(ref)}(?![\w:-])/i
    end
  end
end
