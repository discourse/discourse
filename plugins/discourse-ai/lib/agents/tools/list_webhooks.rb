# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListWebhooks < WebhookReadTool
        def self.name
          "discourse_list_webhooks"
        end

        def self.translation_key
          "list_webhooks"
        end

        def self.signature
          signature_from_schema(
            description: "List webhooks and their redacted destination information.",
            input_schema: DiscourseMcp::Tools::ListWebhooks::INPUT_SCHEMA,
          )
        end

        def invoke
          read_webhooks do |guardian, args|
            offset = args.fetch("offset", 0)
            limit = args.fetch("limit", WebHookAdministration::PAGE_LIMIT)
            page =
              WebHookAdministration.list(
                guardian:,
                offset:,
                limit:,
                **args.slice("active", "delivery_status").symbolize_keys,
              )
            result = {
              webhooks: page.entries.map { |hook| webhook_json(hook) },
              has_more: page.has_more,
              next_offset: (offset + limit if page.has_more),
            }
            result[:catalog] = WebHookAdministration.catalog if args["include_catalog"]
            result
          end
        end
      end
    end
  end
end
