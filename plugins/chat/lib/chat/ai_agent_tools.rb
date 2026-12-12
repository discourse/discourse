# frozen_string_literal: true

module Chat
  module AiAgentTools
    class ChannelsTool < DiscourseAi::Agents::Tools::RequesterOwnedReadTool
      def self.available?
        SiteSetting.chat_enabled
      end

      def self.accepted_options
        super + [option(:include_direct_messages, type: :boolean)]
      end

      private

      def channel_allowed?(channel, guardian)
        channel &&
          (
            !channel.direct_message_channel? ||
              (
                options[:include_direct_messages] &&
                  channel.allowed_user_ids.include?(guardian.user.id)
              )
          )
      end
    end

    class ListChatChannels < ChannelsTool
      def self.name
        "discourse_list_chat_channels"
      end

      def self.translation_key
        "list_chat_channels"
      end

      def self.signature
        signature_with_schema(
          description: "List chat channels followed by the requester.",
          parameters: [],
        )
      end

      def invoke
        guardian = requester_guardian!
        unless self.class.available? && guardian.can_chat?
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_read_failed"))
        end

        result = Chat::ListUserChannels.call(guardian:)
        if result.failure?
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_read_failed"))
        end
        channels = result.structured[:public_channels] + result.structured[:direct_message_channels]
        rows =
          channels.filter_map do |channel|
            next unless channel_allowed?(channel, guardian)

            {
              id: channel.id,
              title: channel.title(guardian.user),
              status: channel.status,
              direct_message: channel.direct_message_channel?,
            }
          end
        bounded_read_result(
          { channels: rows },
          retry_message: I18n.t("discourse_ai.ai_bot.bundled_tools.chat_read_failed"),
        )
      rescue Discourse::InvalidAccess
        private_read_error
      end
    end

    class GetChatMessages < ChannelsTool
      def self.name
        "discourse_get_chat_messages"
      end

      def self.translation_key
        "get_chat_messages"
      end

      def self.signature
        signature_with_schema(
          description:
            "Read a page of messages in a visible chat channel. Deleted messages visible to moderators include a deletion time.",
          parameters: [
            { name: "channel_id", description: "Chat channel ID", type: "integer", required: true },
            {
              name: "page_size",
              description: "Number of messages, from 1 to 50. A centered page includes its target.",
              type: "integer",
            },
            { name: "target_message_id", description: "Optional message cursor", type: "integer" },
            {
              name: "direction",
              description: "Page direction",
              type: "string",
              enum: %w[past future],
            },
            { name: "target_date", description: "Optional ISO 8601 date cursor", type: "string" },
          ],
        )
      end

      def invoke
        guardian = requester_guardian!
        unless self.class.available? && guardian.can_chat?
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_read_failed"))
        end

        arguments = parameters.compact
        if arguments.key?(:target_message_id)
          target_message_id = Discourse::Utils.exact_integer(arguments[:target_message_id])
          raise Discourse::InvalidParameters unless target_message_id&.positive?
        end
        target_date = arguments[:target_date]
        if arguments.key?(:target_date)
          raise Discourse::InvalidParameters unless target_date.is_a?(String)

          Time.zone.iso8601(target_date)
        end
        id = Discourse::Utils.exact_integer(arguments[:channel_id])
        page_size = Discourse::Utils.exact_integer(arguments.fetch(:page_size, 50))
        channel = Chat::Channel.find_by(id:) if id&.positive?
        unless page_size&.between?(1, 50) && channel_allowed?(channel, guardian)
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_read_failed"))
        end
        result =
          Chat::ListChannelMessages.call(
            guardian:,
            params: {
              channel_id: id,
              page_size:,
              direction: arguments[:direction],
              target_date:,
              target_message_id:,
            },
            options: {
              track_view: false,
              limit_centered_page: true,
            },
          )
        if result.failure?
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_read_failed"))
        end

        rows =
          Array(result.messages).map do |message|
            row = {
              id: message.id,
              channel_id: message.chat_channel_id,
              user_id: message.user_id,
              username: message.user&.username,
              message: message.message,
              created_at: message.created_at.iso8601,
              edited: message.revisions.any?,
              thread_id: message.thread_id,
              in_reply_to_id: message.in_reply_to_id,
            }
            row[:deleted_at] = message.deleted_at.iso8601 if message.deleted_at
            row
          end
        metadata = result.metadata || {}
        bounded_read_result(
          {
            channel_id: id,
            messages: rows,
            meta: {
              returned: rows.length,
              can_load_more_past: metadata[:can_load_more_past],
              can_load_more_future: metadata[:can_load_more_future],
              target_message_id: metadata[:target_message_id] || target_message_id,
            },
          },
          retry_message: I18n.t("discourse_ai.ai_bot.forum_read.reduce_limit"),
        )
      rescue Discourse::InvalidAccess
        private_read_error
      rescue Discourse::InvalidParameters, ArgumentError
        error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_read_failed"))
      end
    end

    class CreateChatMessage < DiscourseAi::Agents::Tools::RequesterOwnedWriteTool
      def self.accepted_options
        super + [option(:include_direct_messages, type: :boolean)]
      end

      def self.available?
        SiteSetting.chat_enabled
      end

      def self.name
        "discourse_create_chat_message"
      end

      def self.translation_key
        "create_chat_message"
      end

      def self.signature
        signature_with_schema(
          description: "Post a chat message as the requester in an authorized channel.",
          parameters: [
            {
              name: "channel_id",
              description: "Destination chat channel ID",
              type: "integer",
              required: true,
            },
            {
              name: "message",
              description: "Chat message content",
              type: "string",
              required: true,
            },
            { name: "thread_id", description: "Optional destination thread", type: "integer" },
            {
              name: "reply_to_message_id",
              description: "Optional message being replied to",
              type: "integer",
            },
          ],
        )
      end

      def validation_error
        error = super
        return error if error

        message_arguments!(requester_guardian!)
        nil
      rescue RequesterConversationRequired
        private_write_error
      rescue Discourse::InvalidAccess, Discourse::InvalidParameters
        error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_write_failed"))
      end

      def invoke
        guardian = requester_guardian!
        arguments = message_arguments!(guardian)
        MessageRateLimiter.run!(guardian.user)
        result =
          Chat::CreateMessage.call(guardian:, params: arguments, options: { preserve_drafts: true })
        if result.failure?
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_write_failed"))
        end

        record = result.message_instance
        { id: record.id, channel_id: record.chat_channel_id, created_at: record.created_at.iso8601 }
      rescue RequesterConversationRequired
        private_write_error
      rescue Discourse::InvalidAccess, Discourse::InvalidParameters
        error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.chat_write_failed"))
      rescue RateLimiter::LimitExceeded => error
        error_response(error.message)
      end

      private

      def message_arguments!(guardian)
        raise Discourse::InvalidAccess unless self.class.available?

        channel = Chat::Channel.find_by(id: integer_parameter!(:channel_id))
        if !channel || !guardian.can_join_chat_channel?(channel) ||
             (
               channel.direct_message_channel? &&
                 (
                   !options[:include_direct_messages] ||
                     channel.allowed_user_ids.exclude?(guardian.user.id)
                 )
             )
          raise Discourse::InvalidAccess
        end
        message = parameters[:message]
        raise Discourse::InvalidParameters unless message.is_a?(String) && message.present?
        thread_id = integer_parameter!(:thread_id) if parameters[:thread_id]
        in_reply_to_id = integer_parameter!(:reply_to_message_id) if parameters[
          :reply_to_message_id
        ]
        { chat_channel_id: channel.id, message:, thread_id:, in_reply_to_id: }
      end
    end
  end
end
