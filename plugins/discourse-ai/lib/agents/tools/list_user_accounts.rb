# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListUserAccounts < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_users"

        def self.signature
          {
            name: name,
            description:
              "Lists user accounts for staff by status (active, new, staff, suspended, silenced, pending, staged) with optional filter, ordering, paging and email visibility when permitted. Staff only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.staff?
        end

        def invoke
          mcp_operation.list!(
            mcp_arguments,
            guardian: context.user.guardian,
            log_context: "AI agent user listing",
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.list_user_accounts.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
