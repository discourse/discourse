# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetReviewQueueCount < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_review_queue_count"

        def self.signature
          {
            name: name,
            description:
              "Counts the pending items in the review queue that the requester can review. Items about private messages are not counted.",
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.guardian&.can_see_review_queue?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.count!(guardian: context.user.guardian, private_messages: false)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
