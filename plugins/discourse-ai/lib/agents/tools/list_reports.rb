# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListReports < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_reports"

        def self.signature
          {
            name: name,
            description:
              "Lists the site's admin reports the requester can open, with each report's type, title and description. Staff only.",
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.staff?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(guardian: Guardian.new(context.user))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.list_reports.errors.not_allowed"))
        end
      end
    end
  end
end
