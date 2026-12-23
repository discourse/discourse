# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ReadAuthoringGuide < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_read_authoring_guide"

        def self.signature
          {
            name: name,
            description:
              "Reads a page of an authoring skill, its references or a developer guide. Resolve links relative to the guide's directory, and use next_line to read more. Guides describe how to write site code; they do not prove what this site runs. Administrators only.",
            parameters: mcp_parameters(:path, :start_line, :max_lines),
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin? && mcp_tool.available?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.read!(
            parameters[:path].to_s,
            guardian: Guardian.new(context.user),
            start_line: parameters[:start_line],
            max_lines: parameters[:max_lines],
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.authoring_guides.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { path: parameters[:path].to_s }
        end
      end
    end
  end
end
