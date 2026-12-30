# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListSiteSettings < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_site_settings"

        def self.signature
          {
            name: name,
            description:
              "Lists site settings with their current and default values, filtered by category, plugin, exact names or only those changed from the default. Secret and credential-like values are masked. Results can be large, so filter by names, categories or overridden_only, and page with offset and limit. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(mcp_arguments, guardian: context.user.guardian)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.list_site_settings.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
