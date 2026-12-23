# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListReviewableTopics < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_reviewable_topics"

        def self.signature
          {
            name: name,
            description:
              "Lists topics with pending review queue items at or above the review priority threshold, highest score first, with how many flags each has. Page with offset and limit. Private messages are not included.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user && Guardian.new(context.user).can_see_review_queue?
        end

        def invoke
          arguments = mcp_arguments
          # only the requester can authorize this, never the bot's own account
          # private message reads need their own decision, so the agent leaves them out
          mcp_operation.list!(
            guardian: Guardian.new(context.user),
            offset: arguments["offset"],
            limit: arguments["limit"],
            private_messages: false,
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
