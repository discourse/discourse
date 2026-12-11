# frozen_string_literal: true

module DiscourseAi
  module AiBot
    # The stream_reply API may only continue a PM that directly includes both the named user and
    # the agent's bot. Callers must recheck this whenever work resumes after a delay (queueing,
    # model latency, resume tokens) because either participant can be removed in the meantime.
    module StreamReplyParticipation
      def self.current_authorization_user(authorization_user_id, topic_id:, user_id:, bot_user_id:)
        user = User.find_by(id: authorization_user_id)
        return if !user&.admin? || !user.active? || user.suspended? || user.staged?

        user if bot_membership_id(topic_id, user_id:, bot_user_id:)
      end

      # Returns the bot's TopicAllowedUser id, so callers can tell a later re-invitation apart
      # from the membership they originally checked.
      def self.bot_membership_id(topic_id, user_id:, bot_user_id:)
        return if !Topic.private_messages.exists?(id: topic_id)

        allowed_users = TopicAllowedUser.where(topic_id: topic_id)
        return if !allowed_users.exists?(user_id: user_id)

        allowed_users.where(user_id: bot_user_id).pick(:id)
      end

      def self.bot_membership_current?(topic_id, bot_user_id:, membership_id:)
        membership_id.present? && Topic.private_messages.exists?(id: topic_id) &&
          TopicAllowedUser.exists?(id: membership_id, topic_id: topic_id, user_id: bot_user_id)
      end
    end
  end
end
