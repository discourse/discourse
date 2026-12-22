# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SearchSource < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_search_source"

        def self.signature
          {
            name: name,
            description:
              "Finds literal text in the tracked source files of this site's Discourse checkout and returns file paths with line numbers. Use discourse_read_source to read a match. Administrators only.",
            parameters: mcp_parameters(:query, :mode, :max_results),
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin? && mcp_tool.available?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.search!(
            parameters[:query].to_s,
            guardian: Guardian.new(context.user),
            mode: ReadSource::MODES.include?(parameters[:mode]) ? parameters[:mode] : nil,
            max_results: parameters[:max_results],
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.source.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { query: parameters[:query].to_s }
        end
      end
    end
  end
end
