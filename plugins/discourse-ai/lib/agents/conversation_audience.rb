# frozen_string_literal: true

module DiscourseAi
  module Agents
    # Who can read an agent's reply. A conversation is private when only the
    # requester and this site's bots read it. Everything else is shared,
    # including replies that go to no conversation, such as workflows.
    module ConversationAudience
      # Bots are trusted only if this site writes their replies: external bots
      # read conversations with their own API keys.
      def self.private?(context)
        return false if !context&.user

        ids = member_ids(context)
        return false if ids.nil?

        trusted_ids = [
          context.user.id,
          Discourse::SYSTEM_USER_ID,
          *AiAgent.with_llm_replies.with_user.pluck(:user_id),
          *LlmModel.with_user.pluck(:user_id),
        ]
        (ids - trusted_ids).empty?
      end

      # The members of a private message or chat direct message, or nil when
      # the conversation is open to more people than that.
      def self.member_ids(context)
        if context.channel_id.present?
          return if !defined?(Chat::Channel)
          channel = Chat::Channel.find_by(id: context.channel_id)
          return if !channel&.direct_message_channel?
          channel.allowed_user_ids
        elsif context.private_message? && (topic = Topic.find_by(id: context.topic_id))
          return if topic.topic_allowed_groups.exists?
          return if moderators_can_read?(topic)
          topic.topic_allowed_users.pluck(:user_id)
        end
      end

      # see Topic#all_allowed_users
      def self.moderators_can_read?(topic)
        topic.has_flags? || topic.is_official_warning?
      end
    end
  end
end
