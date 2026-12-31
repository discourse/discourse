# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UnsilenceUser < McpWriteTool
        MCP_IDENTIFIER = "discourse_unsilence_user"

        def self.signature
          {
            name: name,
            description:
              "Lifts a user's silence so they can post again. Needs a staff member's approval. Staff only.",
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
          if !user.silenced?
            return error_response(I18n.t("discourse_ai.ai_bot.unsilence_user.errors.not_silenced"))
          end

          nil
        end

        def perform(arguments, guardian)
          mcp_operation.unsilence!(arguments, guardian:, reviewable_id: context.reviewable_id)
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.unsilence_user.errors.not_allowed")
        end
      end
    end
  end
end
