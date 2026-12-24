# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListUserPosts < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_list_user_posts"

        def self.signature
          {
            name: name,
            description:
              "Lists a user's topics and replies by username, newest first. Pages start at 0; meta.has_more says whether another page exists.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          arguments = mcp_arguments
          mcp_operation.list!(
            arguments.fetch("username"),
            guardian: forum_guardian,
            page: arguments["page"],
            limit: arguments["limit"],
          )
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
