# frozen_string_literal: true

module Chat
  # Creates a thread.
  #
  # @example
  #  Chat::CreateThread.call(guardian: guardian, params: { channel_id: 2, original_message_id: 3, title: "Restaurant for Saturday" })
  #
  class CreateThread
    include Service::Base

    # @!method self.call(guardian:, params:)
    #   @param [Guardian] guardian
    #   @param [Hash] params
    #   @option params [Integer] :original_message_id
    #   @option params [Integer] :channel_id
    #   @option params [String,nil] :title
    #   @return [Service::Base::Context]

    params do
      attribute :original_message_id, :integer
      attribute :channel_id, :integer
      attribute :title, :string

      validates :original_message_id, :channel_id, presence: true
      validates :title, length: { maximum: Chat::Thread::MAX_TITLE_LENGTH }
    end

    policy :no_silenced_user
    model :channel
    policy :can_view_channel
    policy :can_create_thread_in_channel
    policy :threading_enabled_for_channel
    model :original_message
    policy :can_see_message_thread

    transaction do
      model :thread, :find_or_create_thread
      step :associate_thread_to_message
    end

    step :publish_new_thread
    step :trigger_chat_thread_created_event

    private

    def no_silenced_user(guardian:)
      !guardian.is_silenced?
    end

    def fetch_channel(params:)
      ::Chat::Channel.find_by(id: params.channel_id)
    end

    def can_view_channel(guardian:, channel:)
      guardian.can_preview_chat_channel?(channel)
    end

    def can_create_thread_in_channel(guardian:, channel:)
      if channel.direct_message_channel?
        return Chat::Channel::Policy::MessageCreation.new(context).call
      end

      guardian.can_join_chat_channel?(channel) &&
        guardian.can_post_in_chatable?(channel.chatable) &&
        guardian.can_create_channel_message?(channel)
    end

    def threading_enabled_for_channel(channel:)
      channel.threading_enabled?
    end

    def fetch_original_message(channel:, params:)
      ::Chat::Message.find_by(id: params.original_message_id, chat_channel_id: params.channel_id)
    end

    def can_see_message_thread(original_message:, guardian:)
      return true if original_message.thread.blank?

      guardian.can_see_chat_thread?(original_message.thread)
    end

    def find_or_create_thread(channel:, original_message:, params:)
      return original_message.thread if original_message.thread

      channel.threads.create(
        title: params.title,
        original_message: original_message,
        original_message_user: original_message.user,
      )
    end

    def associate_thread_to_message(original_message:, thread:)
      original_message.update(thread:)
    end

    def publish_new_thread(channel:, original_message:, thread:)
      ::Chat::Publisher.publish_thread_created!(channel, original_message, thread.id)
    end

    def trigger_chat_thread_created_event(thread:)
      ::DiscourseEvent.trigger(:chat_thread_created, thread)
    end
  end
end
