# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetTopicViewStats < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_get_topic_view_stats"

        def self.signature
          {
            name: name,
            description:
              "Gets up to 300 daily view counts for a topic, oldest first. Each count adds anonymous and logged-in views; it is not a count of unique viewers.",
            parameters: mcp_parameters(:topic_id, :from, :to),
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          mcp_operation.read!(
            parameters[:topic_id],
            guardian: forum_guardian,
            from: parameters[:from].presence,
            to: parameters[:to].presence,
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { topic_id: parameters[:topic_id] }
        end
      end
    end
  end
end
