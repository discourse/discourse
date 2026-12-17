# frozen_string_literal: true

module DiscourseAssign
  # Tracking posts are readable by the whole topic audience (small actions) or by
  # whisperers, so their visibility has to follow the post they link to.
  module TrackingPosts
    REDACTED_CUSTOM_FIELDS = %w[action_code_post_id action_code_path action_code_who].freeze
    DEFERRED_RECONCILE_KEY = :discourse_assign_deferred_tracking_reconcile

    class << self
      def tracking_post_types
        [Post.types[:small_action], Post.types[:whisper]]
      end

      def linked_posts(target, with_deleted: false)
        scope = with_deleted ? Post.with_deleted : Post
        scope.where(
          id:
            PostCustomField.where(name: "action_code_post_id", value: target.id.to_s).select(
              :post_id,
            ),
        ).where(post_type: tracking_post_types)
      end

      def defer_reconcile
        return yield if Thread.current[DEFERRED_RECONCILE_KEY]

        deferred_ids = Set.new
        Thread.current[DEFERRED_RECONCILE_KEY] = deferred_ids
        begin
          result = yield
          reconcile_posts(deferred_ids)
          result
        ensure
          Thread.current[DEFERRED_RECONCILE_KEY] = nil
        end
      end

      def reconcile(post)
        return if !post.is_a?(Post)

        if (deferred_ids = Thread.current[DEFERRED_RECONCILE_KEY])
          deferred_ids.add(post.id)
          return
        end

        reconcile_links(post)
      end

      def reconcile_posts(ids)
        ids.each do |id|
          post = Post.with_deleted.find_by(id: id)
          reconcile_links(post) if post
        end
      end

      def reconcile_links(post)
        linked_posts(post, with_deleted: true).find_each do |tracking_post|
          reconcile_link(tracking_post, post)
        end
        reconcile_tracking_post(post)
      end

      def reconcile_tracking_post(post)
        return if !tracking_post_types.include?(post.post_type)

        target_id =
          PostCustomField.where(post_id: post.id, name: "action_code_post_id").pick(:value)
        return if target_id.blank?

        target = Post.with_deleted.find_by(id: target_id.to_i)
        reconcile_link(post, target)
      end

      def reconcile_link(tracking_post, target)
        if target.nil? || target.hidden? || target.trashed? ||
             tracking_post.topic_id != target.topic_id
          redact(tracking_post)
          return
        end

        post_type = post_type_for(target)
        if tracking_post.post_type != post_type
          tracking_post.update_columns(post_type: post_type, updated_at: Time.zone.now)
        end
      end

      def redact(post)
        post.trash!(Discourse.system_user)
        post.update_columns(raw: "", cooked: "", action_code: nil, updated_at: Time.zone.now)
        PostCustomField.where(post_id: post.id, name: REDACTED_CUSTOM_FIELDS).delete_all
      end

      def post_type_for(target)
        if SiteSetting.assigns_public && !target.whisper?
          Post.types[:small_action]
        else
          Post.types[:whisper]
        end
      end
    end
  end
end
