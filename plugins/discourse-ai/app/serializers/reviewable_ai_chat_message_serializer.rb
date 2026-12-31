# frozen_string_literal: true

require_dependency "reviewable_serializer"

class ReviewableAiChatMessageSerializer < ReviewableSerializer
  payload_attributes :accuracies, :message_cooked
  target_attributes :cooked
  attributes :target_id

  has_one :chat_channel, serializer: AiChatChannelSerializer, root: false, embed: :objects

  def chat_channel
    object.chat_message&.chat_channel
  end

  def target_id
    live_chat_message&.id
  end

  def cooked
    live_chat_message&.cooked
  end

  private

  def live_chat_message
    return @live_chat_message if defined?(@live_chat_message)

    message = object.chat_message
    @live_chat_message = message && !message.trashed? ? message : nil
  end
end
