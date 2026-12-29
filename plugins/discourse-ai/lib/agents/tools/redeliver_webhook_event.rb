# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class RedeliverWebhookEvent < WebhookWriteTool
        MCP_IDENTIFIER = "discourse_redeliver_webhook_event"

        def self.signature
          {
            name: name,
            description:
              "Redelivers one non-ping webhook event to the webhook's destination and returns the recorded delivery status. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        protected

        def description_args
          { webhook_id: parameters[:webhook_id], event_id: parameters[:event_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.redeliver!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
