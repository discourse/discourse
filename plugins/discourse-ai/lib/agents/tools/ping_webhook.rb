# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class PingWebhook < WebhookWriteTool
        def self.name
          "discourse_ping_webhook"
        end

        def self.translation_key
          "ping_webhook"
        end

        def self.signature
          signature_from_schema(
            description: "Send an approved test event to the webhook destination.",
            input_schema: DiscourseMcp::Tools::PingWebhook::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_webhook do |guardian, args|
            hook =
              WebHookAdministration.ping(
                guardian:,
                webhook_id: args.fetch("webhook_id"),
                fingerprint: args.fetch("expected_destination_fingerprint"),
                confirmations: args,
              )
            { webhook_id: hook.id, enqueued: true, delivery_succeeded: nil }
          end
        end
      end
    end
  end
end
