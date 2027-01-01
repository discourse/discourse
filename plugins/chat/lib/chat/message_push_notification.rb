# frozen_string_literal: true

module Chat
  class MessagePushNotification
    def initialize(user, payload)
      @user = user
      @mention = payload[:notification_type] == Notification.types[:chat_mention]
      @message = Chat::Message.find_by(id: payload[:chat_message_id])
      @membership = @message&.chat_channel&.membership_for(user)
    end

    def visible?
      return false if !@membership || @membership.muted? || @membership.notifications_never?
      return false if !@mention && !@membership.notifications_always?
      return false if @message.chat_channel.public_channel? && !@membership.following?
      return false if !@mention && !@message.channel_stream? && thread_membership&.muted?

      guardian = @user.guardian
      guardian.recipient_can_chat?(@user) && guardian.can_see_chat_message?(@message) &&
        guardian.can_see_chat_message_thread?(@message)
    end

    def unread?
      return false if !@membership

      # A broadcast reply can be read in either the channel or the thread.
      memberships = []
      memberships << @membership if @message.channel_stream?
      memberships << thread_membership if @message.thread_reply?
      memberships.compact!
      memberships.any? &&
        memberships.none? do |membership|
          Chat::Notifier.user_has_seen_message?(membership, @message.id)
        end
    end

    private

    def thread_membership
      @thread_membership ||= @message.thread&.membership_for(@user)
    end
  end
end
