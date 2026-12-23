# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListBookmarks < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_bookmark_list"

        def self.signature
          {
            name: name,
            description:
              "Lists the requester's own bookmarks, newest first, with each bookmark's name, reminder time and the topic or post it points to. Bookmarks on private messages are not included.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          # private message reads need their own decision
          mcp_operation.list!(
            mcp_arguments,
            guardian: Guardian.new(context.user),
            private_messages: false,
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
