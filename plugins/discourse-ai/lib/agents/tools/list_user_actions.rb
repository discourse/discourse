# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListUserActions < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_list_user_actions"

        def self.signature
          {
            name: name,
            description:
              "Lists a user's activity by username, newest first: likes, topics, replies, mentions, quotes, edits and more. Filter with action_types and page with offset and limit. Private message activity is not included.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          # private message reads need their own decision, so the agent passes no block
          mcp_operation.list!(mcp_arguments, guardian: forum_guardian)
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
