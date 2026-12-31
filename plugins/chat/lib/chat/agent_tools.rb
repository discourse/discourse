# frozen_string_literal: true

module Chat
  module AgentTools
    class ListChatChannels < DiscourseAi::Agents::Tools::McpTool
      prepend DiscourseAi::Agents::Tools::PrivateConversationOnly

      MCP_IDENTIFIER = "chat_channel_list"

      def self.signature
        {
          name: name,
          description:
            "Lists chat channels followed by the requester, including direct-message channels, with each channel's ID, title, status and whether it is a direct message.",
        }
      end

      def self.available_for_context?(context)
        mcp_tool.available? && !!context&.user&.guardian&.can_chat?
      end

      def invoke
        mcp_operation.list!(user: context.user, guardian: context.user.guardian)
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end
    end

    class GetChatMessages < DiscourseAi::Agents::Tools::McpTool
      prepend DiscourseAi::Agents::Tools::PrivateConversationOnly

      MCP_IDENTIFIER = "discourse_get_chat_messages"

      def self.signature
        {
          name: name,
          description:
            "Reads a bounded page of messages from a chat channel the requester can see, without marking messages as read or updating last viewed state. Use page_size with direction (past or future) to narrow results; target_date or target_message_id without direction returns a fixed window around the target.",
          json_schema: mcp_json_schema,
        }
      end

      def self.available_for_context?(context)
        mcp_tool.available? && !!context&.user&.guardian&.can_chat?
      end

      def invoke
        mcp_operation.list!(mcp_arguments, guardian: context.user.guardian, track_view: false)
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end
    end

    class SendChatMessage < DiscourseAi::Agents::Tools::McpTool
      prepend DiscourseAi::Agents::Tools::PrivateConversationOnly

      MCP_IDENTIFIER = "chat_message_create"

      def self.signature
        {
          name: name,
          description:
            "Sends a message to a chat channel as the requester. Optional thread_id or reply_to_message_id replies inside a thread or to a message.",
          json_schema: mcp_json_schema,
        }
      end

      def self.available_for_context?(context)
        mcp_tool.available? && !!context&.user&.human? && !!context.user.guardian.can_chat?
      end

      def invoke
        return error_response(I18n.t("invalid_access")) if !context&.user&.human?

        DiscourseAi::AiBot::Playground.suppress_chat_reply do
          mcp_operation.create!(
            mcp_arguments,
            guardian: context.user.guardian,
            preserve_drafts: true,
          )
        end
      rescue RateLimiter::LimitExceeded => e
        error_response(e.description)
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end
    end
  end
end
