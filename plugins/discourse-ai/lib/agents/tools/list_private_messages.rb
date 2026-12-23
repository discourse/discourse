# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListPrivateMessages < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_private_messages"

        def self.signature
          {
            name: name,
            description:
              "Lists the requester's own private messages, newest first: the inbox, sent, archive, unread or new mailbox, or the inbox or archive of a group the requester belongs to. Each message has its topic ID, title, participants and unread state. Use discourse_read_private_message with a topic ID to read one. Page with page and per_page.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          # only the requester's own messages, even for an admin who can open any mailbox
          mcp_operation.list!(
            mcp_arguments,
            user: context.user,
            guardian: context.user.guardian,
            members_only: true,
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.list_private_messages.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
