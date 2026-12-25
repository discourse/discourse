# frozen_string_literal: true

module DiscourseSuggestedEdits
  module Publisher
    module_function

    def channel(topic)
      "/suggested-edits/topic/#{topic.id}"
    end

    # @param resolved_suggestions [Hash] user ids by the id of their resolved suggestion
    def publish_post_update(post:, resolved_suggestions: {})
      topic = post.topic
      return unless topic

      publish_pending_count(post:, topic:)
      resolved_suggestions.each do |suggestion_id, user_id|
        MessageBus.publish(
          channel(topic),
          { type: "suggested_edit_resolved", suggestion_id: },
          user_ids: [user_id],
        )
      end
    end

    def publish_pending_count(post:, topic:)
      # Empty targets are rejected, and without any the message would reach everyone.
      audience = review_audience_publish_options(post:, topic:).compact_blank
      return if audience.empty?

      MessageBus.publish(
        channel(topic),
        {
          type: "suggested_edits_changed",
          pending_count: SuggestedEdit.pending.where(post_id: post.id).count,
        },
        **audience,
      )
    end

    def review_audience_publish_options(post:, topic:)
      if topic.private_message?
        reviewers = topic.all_allowed_users
        reviewers = in_groups(reviewers, review_group_ids) if !logged_in?(review_group_ids)
        { user_ids: always_notified_user_ids(post) | reviewers.pluck(:id) }
      elsif topic.category_missing?
        # Only admins can see these, but `secure_group_ids` is nil as for a public topic.
        { user_ids: always_notified_user_ids(post) }
      elsif topic.secure_group_ids.nil? || logged_in?(topic.secure_group_ids)
        {
          user_ids: [post.user_id].compact,
          group_ids: review_group_ids | [Group::AUTO_GROUPS[:admins]],
        }
      elsif logged_in?(review_group_ids)
        { user_ids: always_notified_user_ids(post), group_ids: topic.secure_group_ids }
      else
        reviewers = in_groups(in_groups(User.all, review_group_ids), topic.secure_group_ids)
        { user_ids: always_notified_user_ids(post) | reviewers.pluck(:id) }
      end
    end

    def review_group_ids
      SiteSetting.suggested_edits_review_groups_map
    end

    # This group has no membership rows, so it can't be looked up like the others.
    def logged_in?(group_ids)
      group_ids.include?(Group::AUTO_GROUPS[:logged_in_users])
    end

    def in_groups(users, group_ids)
      users.where(id: GroupUser.where(group_id: group_ids).select(:user_id))
    end

    def always_notified_user_ids(post)
      author_ids = post.user&.guardian&.can_see?(post) ? [post.user_id] : []
      User.human_users.where(admin: true).pluck(:id) | author_ids
    end
  end
end
