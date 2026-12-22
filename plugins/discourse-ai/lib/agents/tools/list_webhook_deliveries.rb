# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListWebhookDeliveries < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_webhook_events"
        # delivery bodies can hold private messages, so the agent gets metadata only
        CONTENT_FIELDS = %i[include_content confirm_sensitive_content content_limit].freeze

        def self.signature
          {
            name: name,
            description:
              "Lists recent deliveries of one webhook, newest first, with their HTTP status and duration. Request and response bodies are not included. Administrators only.",
            json_schema: mcp_json_schema(without: CONTENT_FIELDS),
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(mcp_arguments, guardian: Guardian.new(context.user))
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
