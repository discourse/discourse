# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetPostReplies < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_get_post_replies"

        def self.signature
          {
            name: name,
            description:
              "Follows the replies around one post. reply_ids lists the IDs of every reply below it, direct_replies returns up to 20 posts that reply to it, with an excerpt of each, and reply_history returns the posts it replies to. Use discourse_read_post for a post's full text.",
            parameters: mcp_parameters(:post_id, :mode, :after_post_number),
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          # up to 20 full posts can be far larger than the model's context
          mcp_operation.read!(
            parameters[:post_id],
            guardian: forum_guardian,
            mode: parameters[:mode].presence || "reply_ids",
            after_post_number: parameters[:after_post_number].presence,
            include_raw: false,
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { post_id: parameters[:post_id] }
        end
      end
    end
  end
end
