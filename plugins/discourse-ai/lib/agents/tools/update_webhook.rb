# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateWebhook < WebhookWriteTool
        MCP_IDENTIFIER = "discourse_update_webhook"

        def self.signature
          {
            name: name,
            description:
              "Updates supplied fields of a webhook, preserving omitted fields. Needs an administrator's approval. Relationship arrays replace the current list. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        protected

        def description_args
          { webhook_id: parameters[:webhook_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.update!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
