# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class RedeliverWebhookEvent < WebhookWriteTool
        def self.name
          "discourse_redeliver_webhook_event"
        end

        def self.translation_key
          "redeliver_webhook_event"
        end

        def self.signature
          signature_from_schema(
            description:
              "Redeliver an approved webhook event if its status and destination still match.",
            input_schema: DiscourseMcp::Tools::RedeliverWebhookEvent::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_webhook do |guardian, args|
            redelivery =
              WebHookAdministration.redeliver(
                guardian:,
                webhook_id: args.fetch("webhook_id"),
                event_id: args.fetch("event_id"),
                fingerprint: args.fetch("expected_destination_fingerprint"),
                expected_event_status: args.fetch("expected_event_status"),
                confirmations: args,
              )
            event = redelivery.event
            {
              webhook_id: event.web_hook_id,
              event_id: event.id,
              attempted: redelivery.attempted,
              scheduled: !redelivery.attempted,
              delivery_succeeded: (event.status.between?(200, 299) if redelivery.attempted),
              event: WebHookEventSummarySerializer.new(event, root: false).as_json,
            }
          end
        end
      end
    end
  end
end
