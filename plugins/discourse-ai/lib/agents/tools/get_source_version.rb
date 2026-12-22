# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetSourceVersion < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_source_version"

        def self.signature
          {
            name: name,
            description:
              "Reports this site's Discourse version, the Git revision it runs, and whether its checkout has local edits. Administrators only.",
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin? && mcp_tool.available?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          { source: mcp_operation.read!(guardian: Guardian.new(context.user)) }
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.get_source_version.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
