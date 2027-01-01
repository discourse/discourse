# frozen_string_literal: true

module Chat
  class UnpinMessage
    include Service::Base

    params do
      attribute :message_id, :integer
      attribute :channel_id, :integer

      validates :message_id, presence: true
      validates :channel_id, presence: true
    end

    model :message
    policy :can_unpin
    model :pin
    step :destroy_pin
    step :publish_unpin_event

    private

    def fetch_message(params:)
      Chat::Message
        .with_deleted_threads
        .includes(:chat_channel)
        .find_by(id: params.message_id, chat_channel_id: params.channel_id)
    end

    def can_unpin(guardian:, message:)
      guardian.can_manage_chat_message_pin?(message)
    end

    def fetch_pin(message:)
      message.pinned_message
    end

    def destroy_pin(pin:)
      pin.destroy!
    end

    def publish_unpin_event(message:, guardian:)
      Chat::Publisher.publish_unpin!(message.chat_channel, message, guardian.user)
    end
  end
end
