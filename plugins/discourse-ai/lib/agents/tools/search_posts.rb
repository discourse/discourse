# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SearchPosts < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_search_posts"

        def self.signature
          {
            name: name,
            description:
              "Runs full-page post search and returns matching posts with excerpts, topics, users, categories and tags. Page with page.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          guardian = forum_guardian
          result =
            mcp_operation.search!(
              mcp_arguments,
              guardian:,
              exclude_private_messages:
                !(guardian.authenticated? && McpAppSetup.private_conversation?(context)),
            )
          topics = result[:topics] || []
          record_forum_reads(
            guardian,
            category_ids: topics.filter_map { it[:category_id] }.uniq,
            pm_topic_ids: topics.select { it[:category_id].nil? && it[:tags].present? }.pluck(:id),
          )
          result
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
