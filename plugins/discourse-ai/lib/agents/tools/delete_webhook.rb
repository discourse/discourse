# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteWebhook < WebhookWriteTool
        def self.name
          "discourse_delete_webhook"
        end

        def self.translation_key
          "delete_webhook"
        end

        def self.signature
          signature_from_schema(
            description:
              "Delete the approved webhook matching the expected destination fingerprint.",
            input_schema: DiscourseMcp::Tools::DeleteWebhook::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_webhook do |guardian, args|
            hook =
              WebHookAdministration.destroy!(
                guardian:,
                webhook_id: args.fetch("webhook_id"),
                fingerprint: args.fetch("expected_destination_fingerprint"),
                confirmations: args,
              )
            { deleted: true, webhook_id: hook.id }
          end
        end
      end
    end
  end
end
