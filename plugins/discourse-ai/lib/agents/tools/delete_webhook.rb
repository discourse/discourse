# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteWebhook < WebhookWriteTool
        MCP_IDENTIFIER = "discourse_delete_webhook"

        def self.signature
          {
            name: name,
            description:
              "Deletes a webhook and its delivery history. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        protected

        def description_args
          { webhook_id: parameters[:webhook_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.delete!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
