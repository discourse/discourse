# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ReadTopicPosts < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_read_topic_posts"

        def self.signature
          {
            name: name,
            description:
              "Reads selected posts from a topic using selection_mode: latest, earliest, post_ids, around_post, or usernames (note: usernames preserves the opening post unless replies_only is true). Personal messages are not included.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          guardian = forum_guardian
          # private message reads need their own decision, so the agent leaves them out
          mcp_operation.read!(
            mcp_arguments,
            guardian:,
            include_deleted: false,
            include_private_messages: false,
            include_whispers: McpAppSetup.private_conversation?(context),
          ) { |topic| record_forum_reads(guardian, category_ids: [topic.category_id].compact) }
        rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
