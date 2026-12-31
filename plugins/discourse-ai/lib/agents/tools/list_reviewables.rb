# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListReviewables < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_reviewables"
        LEGACY_NAME = "list_reviewables"

        def self.signature
          {
            name: name,
            description:
              "Lists review queue items the requester can review, filtered by status, type, topic, category, priority, user or date range. Page with offset. Items about personal messages are not included.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.guardian&.can_see_review_queue?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          # private message reads need their own decision, so the agent leaves them out
          mcp_operation.list!(
            mcp_arguments,
            guardian: context.user.guardian,
            private_messages: false,
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { type: parameters[:type].presence || "all" }
        end
      end
    end
  end
end
