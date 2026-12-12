# frozen_string_literal: true

module Chat
  module McpTools
    class ListChannels
      REQUIRED_SCOPES = %w[chat:read].freeze
      INPUT_SCHEMA = DiscourseMcp::SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          channels:
            DiscourseMcp::SchemaDefinition.array(
              items:
                DiscourseMcp::SchemaDefinition.object(
                  id: DiscourseMcp::SchemaDefinition.integer,
                  title: DiscourseMcp::SchemaDefinition.string,
                  status: DiscourseMcp::SchemaDefinition.string,
                  direct_message: DiscourseMcp::SchemaDefinition::BOOLEAN,
                ),
            ),
        )

      def self.call(arguments:, request_context:)
        if !request_context.guardian.can_chat?
          raise DiscourseMcp::ToolError, "Unable to list chat channels"
        end
        result = Chat::ListUserChannels.call(guardian: request_context.guardian)
        raise DiscourseMcp::ToolError, "Unable to list chat channels" if result.failure?
        structured = result.structured
        channels =
          (structured[:public_channels] + structured[:direct_message_channels]).map do |channel|
            {
              id: channel.id,
              title: channel.title(request_context.user),
              status: channel.status,
              direct_message: channel.direct_message_channel?,
            }
          end
        DiscourseMcp::ToolHelpers.text_and_structured(channels: channels)
      end
    end

    class ListMessages
      REQUIRED_SCOPES = %w[chat:read].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          required: ["channel_id"],
          channel_id: DiscourseMcp::SchemaDefinition.integer(minimum: 1),
          page_size: DiscourseMcp::SchemaDefinition.integer(minimum: 1, maximum: 50, default: 50),
          target_message_id: DiscourseMcp::SchemaDefinition.integer(minimum: 1),
          direction: DiscourseMcp::SchemaDefinition.string(enum: %w[past future]),
          target_date: DiscourseMcp::SchemaDefinition.string(format: "date-time"),
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          channel_id: DiscourseMcp::SchemaDefinition.integer,
          messages:
            DiscourseMcp::SchemaDefinition.array(
              items:
                DiscourseMcp::SchemaDefinition.object(
                  id: DiscourseMcp::SchemaDefinition.integer,
                  channel_id: DiscourseMcp::SchemaDefinition.integer,
                  user_id: DiscourseMcp::SchemaDefinition.integer(nullable: true),
                  username: DiscourseMcp::SchemaDefinition.string(nullable: true),
                  message: DiscourseMcp::SchemaDefinition.string,
                  created_at: DiscourseMcp::SchemaDefinition.string,
                  edited: DiscourseMcp::SchemaDefinition::BOOLEAN,
                  thread_id: DiscourseMcp::SchemaDefinition.integer(nullable: true),
                  in_reply_to_id: DiscourseMcp::SchemaDefinition.integer(nullable: true),
                ),
            ),
          meta: DiscourseMcp::SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        if !request_context.guardian.can_chat?
          raise DiscourseMcp::ToolError, "Unable to list chat messages"
        end
        result =
          Chat::ListChannelMessages.call(
            params: {
              channel_id: arguments.fetch("channel_id"),
              page_size: arguments.fetch("page_size", 50),
              target_message_id: arguments["target_message_id"],
              direction: arguments["direction"],
              target_date: arguments["target_date"],
            },
            options: {
              # keep MCP's existing last viewed time and last channel updates
              track_view: true,
              limit_centered_page: true,
            },
            guardian: request_context.guardian,
          )
        raise DiscourseMcp::ToolError, "Unable to list chat messages" if result.failure?
        messages =
          Array(result.messages).map do |message|
            {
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
          end
        metadata = result.metadata || {}
        DiscourseMcp::ToolHelpers.text_and_structured(
          channel_id: arguments.fetch("channel_id"),
          messages:,
          meta: {
            returned: messages.length,
            can_load_more_past: metadata[:can_load_more_past],
            can_load_more_future: metadata[:can_load_more_future],
            target_message_id: metadata[:target_message_id] || arguments["target_message_id"],
          },
        )
      end
    end

    class CreateMessage
      REQUIRED_SCOPES = %w[chat:write].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          required: %w[channel_id message],
          channel_id: DiscourseMcp::SchemaDefinition.integer(minimum: 1),
          message: DiscourseMcp::SchemaDefinition.string(min_length: 1),
          thread_id: DiscourseMcp::SchemaDefinition.integer,
          reply_to_message_id: DiscourseMcp::SchemaDefinition.integer,
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          id: DiscourseMcp::SchemaDefinition.integer,
          channel_id: DiscourseMcp::SchemaDefinition.integer,
          created_at: DiscourseMcp::SchemaDefinition.string,
        )

      def self.call(arguments:, request_context:)
        if !request_context.guardian.can_chat?
          raise DiscourseMcp::ToolError, "Unable to create chat message"
        end
        result =
          Chat::CreateMessage.call(
            params: {
              chat_channel_id: arguments.fetch("channel_id"),
              message: arguments.fetch("message"),
              thread_id: arguments["thread_id"],
              in_reply_to_id: arguments["reply_to_message_id"],
            },
            guardian: request_context.guardian,
            options: {
              preserve_drafts: true,
            },
          )
        raise DiscourseMcp::ToolError, "Unable to create chat message" if result.failure?
        message = result.message_instance
        DiscourseMcp::ToolHelpers.text_and_structured(
          id: message.id,
          channel_id: message.chat_channel_id,
          created_at: message.created_at.iso8601,
        )
      end
    end
  end
end
