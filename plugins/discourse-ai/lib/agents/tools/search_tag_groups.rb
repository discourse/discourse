# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SearchTagGroups < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_search_tag_groups"

        def self.signature
          {
            name: name,
            description:
              "Finds tag groups by name, with the tags in each that the reader can see. q matches part of a name and supports SQL LIKE wildcards; names matches exact names. truncated means there may be more results.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          # a saved call can run after an admin turned tagging off
          if !self.class.mcp_tool.available?
            return error_response(I18n.t("discourse_ai.ai_bot.tag_groups.errors.unavailable"))
          end

          arguments = mcp_arguments
          mcp_operation.search!(
            guardian: forum_guardian,
            q: arguments["q"],
            names: arguments["names"],
            limit: arguments["limit"],
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
