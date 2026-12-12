# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateWebhook < WebhookWriteTool
        def self.name
          "discourse_create_webhook"
        end

        def self.translation_key
          "create_webhook"
        end

        def self.signature
          schema = DiscourseMcp::Tools::CreateWebhook::INPUT_SCHEMA
          signature_from_schema(
            description:
              "Create an approved webhook with a destination URL that has no credentials or query parameters.",
            input_schema: schema.merge(properties: schema.fetch(:properties).except(:secret)),
          )
        end

        def invoke
          administer_webhook do |guardian, args|
            hook =
              WebHookAdministration.create!(
                guardian:,
                values: webhook_values(args),
                confirmations: args,
              )
            { webhook: webhook_json(hook) }
          end
        end
      end
    end
  end
end
