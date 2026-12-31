# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UnsuspendUser < McpWriteTool
        MCP_IDENTIFIER = "discourse_unsuspend_user"

        def self.signature
          {
            name: name,
            description:
              "Lifts a user's suspension so they can log in and post again. Needs a staff member's approval. Staff only.",
            json_schema: mcp_json_schema(without: %w[confirm]),
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.is_staff?
        end

        protected

        def description_args
          { username: parameters[:username] }
        end

        private

        def check(arguments, guardian)
          user = mcp_operation.check!(arguments, guardian:)
          if !user.suspended?
            return error_response(I18n.t("discourse_ai.ai_bot.unsuspend_user.errors.not_suspended"))
          end

          nil
        end

        def perform(arguments, guardian)
          mcp_operation.unsuspend!(arguments, guardian:, reviewable_id: context.reviewable_id)
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.unsuspend_user.errors.not_allowed")
        end
      end
    end
  end
end
