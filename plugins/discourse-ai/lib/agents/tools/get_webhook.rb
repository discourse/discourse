# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetWebhook < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_webhook"

        def self.signature
          {
            name: name,
            description:
              "Reads one webhook by ID: its destination origin, events, filters and last delivery status, never its secret. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.read!(mcp_arguments, guardian: Guardian.new(context.user))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.webhooks.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { webhook_id: parameters[:webhook_id] }
        end
      end
    end
  end
end
