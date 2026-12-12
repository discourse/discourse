# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateWebhook < WebhookWriteTool
        def self.name
          "discourse_update_webhook"
        end

        def self.translation_key
          "update_webhook"
        end

        def self.signature
          schema = DiscourseMcp::Tools::UpdateWebhook::INPUT_SCHEMA
          signature_from_schema(
            description: "Change an approved webhook using its current destination fingerprint.",
            input_schema:
              schema.merge(
                properties: schema.fetch(:properties).except(:secret, :confirm_clear_secret),
              ),
          )
        end

        def invoke
          administer_webhook do |guardian, args|
            hook =
              WebHookAdministration.update!(
                guardian:,
                webhook_id: args.fetch("webhook_id"),
                fingerprint: args.fetch("expected_destination_fingerprint"),
                expected_active: args.fetch("expected_active"),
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
