# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListWebhookDeliveries < WebhookReadTool
        def self.name
          "discourse_list_webhook_deliveries"
        end

        def self.translation_key
          "list_webhook_deliveries"
        end

        def self.signature
          schema = DiscourseMcp::Tools::ListWebhookEvents::INPUT_SCHEMA
          signature_from_schema(
            description: "List webhook delivery statuses and times.",
            input_schema:
              schema.merge(
                properties:
                  schema.fetch(:properties).except(
                    :include_content,
                    :confirm_sensitive_content,
                    :content_limit,
                  ),
              ),
          )
        end

        def invoke
          read_webhooks do |guardian, args|
            offset = args.fetch("offset", 0)
            limit = args.fetch("limit", WebHookAdministration::PAGE_LIMIT)
            hook, page =
              WebHookAdministration.events(
                guardian:,
                webhook_id: args.fetch("webhook_id"),
                status: args["status"],
                offset:,
                limit:,
              )
            {
              webhook_id: hook.id,
              events:
                page.entries.map do |event|
                  WebHookEventSummarySerializer.new(event, root: false).as_json
                end,
              has_more: page.has_more,
              next_offset: (offset + limit if page.has_more),
            }
          end
        end
      end
    end
  end
end
