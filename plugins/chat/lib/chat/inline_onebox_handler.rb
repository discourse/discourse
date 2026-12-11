# frozen_string_literal: true

module Chat
  class InlineOneboxHandler
    def self.handle(url, route)
      return if MessageOneboxes.viewer_permissions?

      if route[:message_id].present?
        message = Chat::Message.find_by(id: route[:message_id])
        return if !message

        chat_channel = message.chat_channel
        user = message.user
        return if !chat_channel || !user

        thread = message.thread

        title = message_title(message)
      else
        chat_channel = Chat::Channel.find_by(id: route[:channel_id])
        return if !chat_channel

        if route[:thread_id].present?
          thread = chat_channel.threads.find_by(id: route[:thread_id])
          return if !thread

          title =
            if thread.title.present?
              I18n.t(
                "chat.onebox.inline_to_thread",
                chat_channel: chat_channel.name,
                thread_title: thread.title,
              )
            else
              I18n.t("chat.onebox.inline_to_thread_no_title", chat_channel: chat_channel.name)
            end
        else
          title =
            if chat_channel.name.present?
              I18n.t("chat.onebox.inline_to_channel", chat_channel: chat_channel.name)
            end
        end
      end

      guardian = Guardian.new
      return if !guardian.can_preview_anonymous_public_chat_channel?(chat_channel)
      return if thread.present? && !guardian.can_see_chat_thread?(thread)

      { url: url, title: title }
    end

    def self.message_title(message)
      if message.chat_channel.direct_message_channel?
        return I18n.t("chat.onebox.inline_to_direct_message", username: message.user.username)
      end

      I18n.t(
        "chat.onebox.inline_to_message",
        chat_channel: message.chat_channel.name,
        message_id: message.id,
        username: message.user.username,
      )
    end
  end
end
