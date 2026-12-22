# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ReadSource < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_read_source"
        MODES = %w[committed working_tree].freeze

        def self.signature
          {
            name: name,
            description:
              "Reads a page of a tracked source file in this site's Discourse checkout, at the revision the site reports by default. Use next_line to read more, and discourse_search_source to find files. Administrators only.",
            parameters: mcp_parameters(:path, :mode, :start_line, :max_lines),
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
            mode: MODES.include?(parameters[:mode]) ? parameters[:mode] : nil,
            start_line: parameters[:start_line],
            max_lines: parameters[:max_lines],
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.source.errors.not_allowed"))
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
