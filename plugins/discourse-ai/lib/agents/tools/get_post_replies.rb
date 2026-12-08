# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetPostReplies < McpTopicReadTool
        MCP_IDENTIFIER = "discourse_get_post_replies"

        def self.signature
          super.tap do |signature|
            signature[
              :description
            ] += " For paged replies, use direct_replies and pass next_after_post_number as after_post_number."
          end
        end

        def invoke
          arguments = mcp_arguments
          guardian = read_guardian
          post =
            DiscourseMcp::ToolHelpers.find_visible_post!(
              { id: arguments.fetch("post_id") },
              guardian:,
            )
          result = operation.read(post:, arguments:, guardian:)
          case result[:mode]
          when "direct_replies"
            Completions::PostPage.new(result, cursor: :next_after_post_number)
          when "reply_ids"
            Completions::PostPage.new(result, rows_key: :replies)
          else
            Completions::PostPage.new(result)
          end
        rescue DiscourseMcp::ToolError => error
          error_response(error.message)
        end
      end
    end
  end
end
