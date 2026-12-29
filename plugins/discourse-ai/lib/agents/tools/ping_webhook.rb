# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class PingWebhook < WebhookWriteTool
        MCP_IDENTIFIER = "discourse_ping_webhook"

        def self.signature
          {
            name: name,
            description:
              "Enqueues a ping delivery to a webhook's destination. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        protected

        def description_args
          { webhook_id: parameters[:webhook_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.ping!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
