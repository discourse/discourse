# frozen_string_literal: true

module DiscourseAssign
  # Tracking posts are readable by the whole topic audience (small actions) or by
  # whisperers, so their visibility has to follow the post they link to.
  module TrackingPosts
    class << self
      def tracking_post_types
        [Post.types[:small_action], Post.types[:whisper]]
      end

      def linked_posts(target)
        Post.where(
          id:
            PostCustomField.where(name: "action_code_post_id", value: target.id.to_s).select(
              :post_id,
            ),
        ).where(post_type: tracking_post_types)
      end

      def reconcile(target)
        return if !target.is_a?(Post)

        posts = linked_posts(target)
        return if !posts.exists?

        if target.hidden? || target.trashed?
          posts.find_each { |post| post.trash!(Discourse.system_user) }
        else
          posts
            .where.not(topic_id: target.topic_id)
            .find_each { |post| post.trash!(Discourse.system_user) }

          post_type = post_type_for(target)
          posts
            .where(topic_id: target.topic_id)
            .where.not(post_type: post_type)
            .update_all(post_type: post_type, updated_at: Time.zone.now)
        end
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
