# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetReviewable < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_reviewable"

        def self.signature
          {
            name: name,
            description:
              "Reads one review queue item by ID: its target, scores, flags and the actions available to the requester. Set include_explanation for how the score was calculated. Items about private messages are not available.",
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
          mcp_operation.read!(
            arguments.fetch("reviewable_id"),
            guardian: Guardian.new(context.user),
            include_explanation: arguments["include_explanation"],
            private_messages: false,
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { reviewable_id: parameters[:reviewable_id] }
        end
      end
    end
  end
end
