# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetUserStatus < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_user_status_set"

        def self.signature
          {
            name: name,
            description:
              "Sets or clears the requester's own user status. Pass clear: true to clear it, or description and emoji (with optional ends_at ISO 8601 timestamp) to set it.",
            json_schema: mcp_json_schema.except("oneOf"),
          }
        end

        def self.available_for_context?(context)
          super && available_on_site?
        end

        def self.arguments_schema
          mcp_json_schema
        end

        def invoke
          mcp_operation.set!(mcp_arguments, user: context.user)
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"))
        end
      end
    end
  end
end
