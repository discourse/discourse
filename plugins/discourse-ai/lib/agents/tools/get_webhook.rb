# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetWebhook < WebhookReadTool
        def self.name
          "discourse_get_webhook"
        end

        def self.translation_key
          "get_webhook"
        end

        def self.signature
          signature_from_schema(
            description: "Read redacted details for a webhook.",
            input_schema: DiscourseMcp::Tools::GetWebhook::INPUT_SCHEMA,
          )
        end

        def invoke
          read_webhooks do |guardian, args|
            hook = WebHookAdministration.find!(guardian, args.fetch("webhook_id"))
            result = { webhook: webhook_json(hook) }
            result[:catalog] = WebHookAdministration.catalog if args["include_catalog"]
            result
          end
        end
      end
    end
  end
end
