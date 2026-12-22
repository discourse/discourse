# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListNotifications < McpTool
        MCP_IDENTIFIER = "discourse_notification_list"

        def self.signature
          {
            name: name,
            description:
              "Lists the requester's own notifications, newest first, such as replies, mentions, likes and badges. Notifications about private messages and chat thread messages are not included.",
            json_schema: mcp_json_schema,
          }
        end

        # notifications are personal, so other readers of the conversation must not see them
        def self.available_for_context?(context)
          McpAppSetup.private_conversation?(context)
        end

        def invoke
          if !self.class.available_for_context?(context)
            return(
              error_response(
                I18n.t(
                  "discourse_ai.ai_bot.list_notifications.errors.private_conversation_required",
                ),
              )
            )
          end

          # private message and chat message reads need their own decision
          mcp_operation.list!(
            mcp_arguments,
            guardian: Guardian.new(context.user),
            private_messages: false,
            chat: false,
            # keeps the requester's own review mentions; grants no review queue access
            moderation: true,
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
