# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetTheme < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_theme"

        def self.signature
          {
            name: name,
            description:
              "Reads one theme or theme component by ID, including its code fields, settings, translations, and the themes it is attached to. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.read!(mcp_arguments.fetch("theme_id"), guardian: Guardian.new(context.user))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.themes.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { theme_id: parameters[:theme_id] }
        end
      end
    end
  end
end
