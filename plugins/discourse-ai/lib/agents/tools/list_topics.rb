# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListTopics < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_topic_list"

        def self.signature
          {
            name: name,
            description:
              "Lists the site's latest topics as the Latest page shows them, pinned topics first, then the most recently active, with each topic's title, category, tags, post count and URL.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          mcp_operation.list!(guardian: forum_guardian, limit: mcp_arguments["limit"])
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
