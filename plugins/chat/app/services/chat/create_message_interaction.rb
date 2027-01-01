# frozen_string_literal: true

module Chat
  # Service responsible for creating and validating a new interaction between a user and a message.
  #
  # @example
  #  Chat::CreateMessageInteraction.call(params: { message_id: 3, action_id: "xxx" }, guardian: guardian)
  #
  class CreateMessageInteraction
    include ::Service::Base

    # @!method self.call(guardian:, params:)
    #   @param [Guardian] guardian
    #   @param [Hash] params
    #   @option params [Integer] :message_id
    #   @option params [Integer] :action_id
    #   @return [Service::Base::Context]
    params do
      attribute :message_id, :integer
      attribute :action_id, :string
      attribute :channel_id, :integer

      validates :action_id, presence: true
      validates :message_id, presence: true
      validates :channel_id, presence: true
    end

    model :message
    policy :can_interact_with_message
    model :action

    transaction do
      model :interaction
      step :trigger_interaction
    end

    private

    def fetch_message(params:)
      Chat::Message.with_deleted_threads.find_by(
        id: params.message_id,
        chat_channel_id: params.channel_id,
      )
    end

    def fetch_action(params:, message:)
      message.blocks&.each do |item|
        found_element =
          item["elements"]&.find { |element| element["action_id"] == params.action_id }
        return found_element if found_element
      end
      nil
    end

    def can_interact_with_message(guardian:, message:)
      guardian.can_join_chat_channel?(message.chat_channel) &&
        guardian.can_see_chat_message_thread?(message)
    end

    def fetch_interaction(guardian:, message:, action:)
      Chat::MessageInteraction.create(user: guardian.user, message:, action:)
    end

    def trigger_interaction(interaction:)
      DiscourseEvent.trigger(:chat_message_interaction, interaction)
    end
  end
end
