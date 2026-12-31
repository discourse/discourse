# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateWebhook < WebhookWriteTool
        MCP_IDENTIFIER = "discourse_create_webhook"

        def self.signature
          {
            name: name,
            description:
              "Creates a webhook. Needs an administrator's approval. Provide payload_url, content_type, and event_type_ids (or wildcard_web_hook=true). Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.create!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
