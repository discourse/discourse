# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class FilterTopics < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_filter_topics"

        def self.signature
          schema = mcp_json_schema
          schema["properties"]["view"]["enum"] = %w[filtered top]
          {
            name: name,
            description:
              "Lists topics using Discourse filter queries (view: filtered) or top topic lists (view: top with top_period). Page with page and per_page.",
            json_schema: schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          guardian = forum_guardian
          result = mcp_operation.list!(mcp_arguments, guardian:)
          record_forum_reads(
            guardian,
            category_ids: result[:results].filter_map { it[:category_id] }.uniq,
          )
          result
        rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
