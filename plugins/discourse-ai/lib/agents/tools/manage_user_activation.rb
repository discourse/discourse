# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ManageUserActivation < McpWriteTool
        MCP_IDENTIFIER = "discourse_manage_user_activation"

        def self.signature
          {
            name: name,
            description:
              "Activates, approves, activates and approves, or deactivates an eligible user account. Needs a staff member's approval. Staff only.",
            json_schema: mcp_json_schema(without: %w[confirm]),
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.is_staff?
        end

        protected

        def description_args
          { username: parameters[:username], action: parameters[:action] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.manage!(arguments, guardian:, log_context: "AI agent user activation")
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.manage_user_activation.errors.not_allowed")
        end
      end
    end
  end
end
