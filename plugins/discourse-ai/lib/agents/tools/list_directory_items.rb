# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListDirectoryItems < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_list_directory_items"

        def self.signature
          {
            name: name,
            description:
              "Lists users from the user directory for a period, with their likes, posts, topics, days visited and other stats. Order by a stat, filter by group or name, and page from 0.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          mcp_operation.list!(mcp_arguments, guardian: forum_guardian)
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
