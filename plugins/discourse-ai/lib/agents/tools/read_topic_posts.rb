# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ReadTopicPosts < McpTopicReadTool
        MCP_IDENTIFIER = "discourse_read_topic_posts"

        def self.signature
          super.tap do |signature|
            signature[
              :description
            ] += " If truncated, use omitted_post_ids with selection_mode post_ids to read the remaining posts."
          end
        end

        def invoke
          Completions::PostPage.new(
            operation.read(arguments: mcp_arguments, guardian: read_guardian),
          )
        rescue DiscourseMcp::ToolError => error
          error_response(error.message)
        end
      end
    end
  end
end
