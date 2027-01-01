# frozen_string_literal: true

module SuggestedEdits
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
          to: MessageBus.audience(:user, user_id),
        )
      end
    end

    def publish_pending_count(post:, topic:)
      reviewer_group_ids =
        SiteSetting.suggested_edits_review_groups_map | [Group::AUTO_GROUPS[:admins]]
      reviewers = MessageBus.audience(:group, any_of: reviewer_group_ids)
      author_ids = post.user&.guardian&.can_see?(post) ? [post.user_id] : []

      MessageBus.publish(
        channel(topic),
        {
          type: "suggested_edits_changed",
          pending_count: SuggestedEdit.pending.where(post_id: post.id).count,
        },
        to: topic.audience.and(reviewers.or(:user, any_of: author_ids)),
      )
    end
  end
end
