# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListThemes < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_themes"

        def self.signature
          {
            name: name,
            description:
              "Lists this site's themes and theme components by name, with whether each is enabled or the default. Use #{GetTheme.name} for one theme's code, settings and translations. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin?
        end

        def invoke
          arguments = mcp_arguments
          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(
            guardian: Guardian.new(context.user),
            limit: arguments["limit"],
            offset: arguments["offset"],
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.themes.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
