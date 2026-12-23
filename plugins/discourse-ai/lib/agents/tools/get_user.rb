# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetUser < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_get_user"

        def self.signature
          {
            name: name,
            description:
              "Reads a user's profile by username: name, trust level, join date, bio and whether they are staff.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          mcp_operation.read!(mcp_arguments.fetch("username"), guardian: forum_guardian)
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { username: parameters[:username] }
        end
      end
    end
  end
end
