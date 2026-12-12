# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module WebHookSupport
      PAGE_LIMIT = 50
      MAX_CONTENT_LENGTH = 4_000
      CREDENTIAL_KEYS =
        /secret|token|password|passphrase|private.?key|api.?key|access.?key|authorization|cookie|signature|credential/i
      HOOK_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          destination_origin: SchemaDefinition.string(nullable: true),
          destination_fingerprint: SchemaDefinition.string,
          content_type: SchemaDefinition.string(nullable: true),
          last_delivery_status: SchemaDefinition.string(nullable: true),
          active: SchemaDefinition::BOOLEAN,
          wildcard_web_hook: SchemaDefinition::BOOLEAN,
          verify_certificate: SchemaDefinition::BOOLEAN,
          secret_configured: SchemaDefinition::BOOLEAN,
          event_type_ids: SchemaDefinition::ARRAY,
          category_ids: SchemaDefinition::ARRAY,
          tag_ids: SchemaDefinition::ARRAY,
          group_ids: SchemaDefinition::ARRAY,
          relationships_truncated: SchemaDefinition::BOOLEAN,
        )
      EVENT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[
            request_payload_preview
            response_body_preview
            content_truncated
            content_omitted
          ],
          id: SchemaDefinition.integer,
          webhook_id: SchemaDefinition.integer,
          status: SchemaDefinition.integer,
          duration_ms: SchemaDefinition.integer,
          created_at: SchemaDefinition.string(nullable: true),
          redelivering: SchemaDefinition::BOOLEAN,
          request_payload_preview: SchemaDefinition.string(nullable: true),
          response_body_preview: SchemaDefinition.string(nullable: true),
          content_truncated: SchemaDefinition::BOOLEAN,
          content_omitted: SchemaDefinition::BOOLEAN,
        )

      ID_SCHEMA = SchemaDefinition.integer(minimum: 1).freeze
      IDS_SCHEMA =
        SchemaDefinition.array(items: ID_SCHEMA, max_items: 100, unique_items: true).freeze
      FINGERPRINT_SCHEMA =
        SchemaDefinition.string(min_length: 64, max_length: 64, pattern: "^[a-f0-9]{64}$").freeze
      PAGINATION_PROPERTIES = {
        limit: SchemaDefinition.integer(minimum: 1, maximum: PAGE_LIMIT),
        offset: SchemaDefinition.integer(minimum: 0, maximum: 1_000_000),
      }.freeze
      IDENTITY_PROPERTIES = {
        webhook_id: ID_SCHEMA,
        expected_destination_fingerprint: FINGERPRINT_SCHEMA,
      }.freeze
      INPUT_PROPERTIES = {
        payload_url: SchemaDefinition.string(min_length: 1, max_length: 2_048),
        content_type:
          SchemaDefinition.string(enum: %w[application/json application/x-www-form-urlencoded]),
        secret: SchemaDefinition.string(max_length: 1_024),
        active: SchemaDefinition::BOOLEAN,
        verify_certificate: SchemaDefinition::BOOLEAN,
        wildcard_web_hook: SchemaDefinition::BOOLEAN,
        event_type_ids: IDS_SCHEMA,
        category_ids: IDS_SCHEMA,
        tag_ids: IDS_SCHEMA,
        group_ids: IDS_SCHEMA,
        confirm_activate: SchemaDefinition::BOOLEAN,
        confirm_wildcard: SchemaDefinition::BOOLEAN,
        confirm_insecure_http: SchemaDefinition::BOOLEAN,
        confirm_disable_tls_verification: SchemaDefinition::BOOLEAN,
      }.freeze

      module_function

      def json(web_hook)
        WebHookSummarySerializer.new(web_hook, root: false).as_json
      end

      def event_json(event, web_hook, include_content: false, content_limit: 1_000)
        result = WebHookEventSummarySerializer.new(event, root: false).as_json
        if include_content
          payload = preview(event.payload, web_hook, content_limit)
          response = preview(event.response_body, web_hook, content_limit)
          result.merge!(
            request_payload_preview: payload[:text],
            response_body_preview: response[:text],
            content_truncated: payload[:truncated] || response[:truncated],
            content_omitted: payload[:omitted] || response[:omitted],
          )
        end
        result
      end

      def error_message(error)
        I18n.t("mcp.errors.#{error.code}", **error.details)
      end

      def preview(value, web_hook, limit)
        if value.blank? || value.bytesize > WebHookAdministration::MAX_INSPECTION_BYTES
          return { text: nil, truncated: false, omitted: value.present? }
        end
        data = JSON.parse(value)
        filter =
          ActiveSupport::ParameterFilter.new(
            Rails.application.config.filter_parameters + [CREDENTIAL_KEYS],
          )
        text = JSON.generate(filter.filter("content" => data)["content"])
        credentials = [web_hook.secret, web_hook.payload_url]
        uri = URI.parse(web_hook.payload_url)
        if uri.is_a?(URI::HTTP)
          credentials.concat([uri.request_uri, uri.path, uri.query, uri.user, uri.password])
          # Short standalone query values would mask unrelated prose and numeric IDs.
          credentials.concat(
            URI
              .decode_www_form(uri.query.to_s)
              .filter_map { |_, query_value| query_value if query_value.length >= 4 },
          )
        end
        credentials
          .reject { |credential| credential.blank? || credential == "/" }
          .uniq
          .sort_by { |credential| -credential.length }
          .each do |credential|
            encoded = JSON.generate(credential)[1...-1]
            text = text.gsub(encoded, "[FILTERED]") if text.include?(encoded)
          end
        { text: text.first(limit), truncated: text.length > limit, omitted: false }
      rescue JSON::ParserError,
             JSON::GeneratorError,
             Encoding::UndefinedConversionError,
             URI::Error,
             ArgumentError
        { text: nil, truncated: false, omitted: true }
      end
    end

    class ListWebhooks
      REQUIRED_SCOPES = [Scopes::WEBHOOKS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          **WebHookSupport::PAGINATION_PROPERTIES,
          active: SchemaDefinition::BOOLEAN,
          delivery_status: SchemaDefinition.string(enum: %w[inactive failed successful disabled]),
          include_catalog: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[catalog],
          webhooks: SchemaDefinition.array(items: WebHookSupport::HOOK_SCHEMA),
          has_more: SchemaDefinition::BOOLEAN,
          next_offset: SchemaDefinition.integer(nullable: true),
          catalog: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", WebHookSupport::PAGE_LIMIT)
        page =
          WebHookAdministration.list(
            guardian: request_context.guardian,
            offset:,
            limit:,
            **arguments.slice("active", "delivery_status").symbolize_keys,
          )
        result = {
          webhooks: page.entries.map { |hook| WebHookSupport.json(hook) },
          has_more: page.has_more,
          next_offset: (offset + limit if page.has_more),
        }
        result[:catalog] = WebHookAdministration.catalog if arguments["include_catalog"]
        ToolHelpers.text_and_structured(result)
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end

    class GetWebhook
      REQUIRED_SCOPES = ListWebhooks::REQUIRED_SCOPES
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[webhook_id],
          webhook_id: WebHookSupport::ID_SCHEMA,
          include_catalog: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[catalog],
          webhook: WebHookSupport::HOOK_SCHEMA,
          catalog: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        hook = WebHookAdministration.find!(request_context.guardian, arguments.fetch("webhook_id"))
        result = { webhook: WebHookSupport.json(hook) }
        result[:catalog] = WebHookAdministration.catalog if arguments["include_catalog"]
        ToolHelpers.text_and_structured(result)
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end

    class ListWebhookEvents
      REQUIRED_SCOPES = ListWebhooks::REQUIRED_SCOPES
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[webhook_id],
          **WebHookSupport::PAGINATION_PROPERTIES,
          webhook_id: WebHookSupport::ID_SCHEMA,
          status: SchemaDefinition.string(enum: %w[all successful failed]),
          include_content: SchemaDefinition::BOOLEAN,
          confirm_sensitive_content: SchemaDefinition::BOOLEAN,
          content_limit:
            SchemaDefinition.integer(minimum: 100, maximum: WebHookSupport::MAX_CONTENT_LENGTH),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          webhook_id: SchemaDefinition.integer,
          events: SchemaDefinition.array(items: WebHookSupport::EVENT_SCHEMA),
          has_more: SchemaDefinition::BOOLEAN,
          next_offset: SchemaDefinition.integer(nullable: true),
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        webhook_id = arguments.fetch("webhook_id")
        WebHookAdministration.find!(guardian, webhook_id)
        include_content = arguments.fetch("include_content", false)
        if include_content
          WebHookAdministration.confirmed!(arguments, "confirm_sensitive_content")
          request_context.ensure_scopes!([Scopes::PRIVATE_MESSAGES_READ])
        end
        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", WebHookSupport::PAGE_LIMIT)
        hook, page =
          WebHookAdministration.events(
            guardian:,
            webhook_id:,
            status: arguments["status"],
            include_content:,
            offset:,
            limit:,
          )
        ToolHelpers.text_and_structured(
          webhook_id: hook.id,
          events:
            page.entries.map do |event|
              WebHookSupport.event_json(
                event,
                hook,
                include_content:,
                content_limit: arguments.fetch("content_limit", 1_000),
              )
            end,
          has_more: page.has_more,
          next_offset: (offset + limit if page.has_more),
        )
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end

    class CreateWebhook
      REQUIRED_SCOPES = [Scopes::WEBHOOKS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[payload_url content_type confirm_external_delivery],
          **WebHookSupport::INPUT_PROPERTIES,
          confirm_external_delivery: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(webhook: WebHookSupport::HOOK_SCHEMA)

      def self.call(arguments:, request_context:)
        hook =
          WebHookAdministration.create!(
            guardian: request_context.guardian,
            values: arguments.slice(*WebHookAdministration::CONFIGURATION_FIELDS),
            confirmations: arguments,
          )
        ToolHelpers.text_and_structured(webhook: WebHookSupport.json(hook))
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end

    class UpdateWebhook
      REQUIRED_SCOPES = CreateWebhook::REQUIRED_SCOPES
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[webhook_id expected_destination_fingerprint expected_active confirm_update],
          **WebHookSupport::INPUT_PROPERTIES,
          **WebHookSupport::IDENTITY_PROPERTIES,
          expected_active: SchemaDefinition::BOOLEAN,
          confirm_external_delivery: SchemaDefinition::BOOLEAN,
          confirm_update: SchemaDefinition::BOOLEAN,
          confirm_scope_replacement: SchemaDefinition::BOOLEAN,
          confirm_clear_secret: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA = CreateWebhook::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        hook =
          WebHookAdministration.update!(
            guardian: request_context.guardian,
            webhook_id: arguments.fetch("webhook_id"),
            fingerprint: arguments.fetch("expected_destination_fingerprint"),
            expected_active: arguments.fetch("expected_active"),
            values: arguments.slice(*WebHookAdministration::CONFIGURATION_FIELDS),
            confirmations: arguments,
          )
        ToolHelpers.text_and_structured(webhook: WebHookSupport.json(hook))
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end

    class DeleteWebhook
      REQUIRED_SCOPES = CreateWebhook::REQUIRED_SCOPES
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[webhook_id expected_destination_fingerprint confirm_delete],
          **WebHookSupport::IDENTITY_PROPERTIES,
          confirm_delete: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          deleted: SchemaDefinition::BOOLEAN,
          webhook_id: SchemaDefinition.integer,
        )

      def self.call(arguments:, request_context:)
        hook =
          WebHookAdministration.destroy!(
            guardian: request_context.guardian,
            webhook_id: arguments.fetch("webhook_id"),
            fingerprint: arguments.fetch("expected_destination_fingerprint"),
            confirmations: arguments,
          )
        ToolHelpers.text_and_structured(deleted: true, webhook_id: hook.id)
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end

    class PingWebhook
      REQUIRED_SCOPES = CreateWebhook::REQUIRED_SCOPES
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[webhook_id expected_destination_fingerprint confirm_external_request],
          **WebHookSupport::IDENTITY_PROPERTIES,
          confirm_external_request: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          webhook_id: SchemaDefinition.integer,
          enqueued: SchemaDefinition::BOOLEAN,
          delivery_succeeded: SchemaDefinition::BOOLEAN_OR_NULL,
        )

      def self.call(arguments:, request_context:)
        hook =
          WebHookAdministration.ping(
            guardian: request_context.guardian,
            webhook_id: arguments.fetch("webhook_id"),
            fingerprint: arguments.fetch("expected_destination_fingerprint"),
            confirmations: arguments,
          )
        ToolHelpers.text_and_structured(
          webhook_id: hook.id,
          enqueued: true,
          delivery_succeeded: nil,
        )
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end

    class RedeliverWebhookEvent
      REQUIRED_SCOPES = CreateWebhook::REQUIRED_SCOPES
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[
            webhook_id
            event_id
            expected_destination_fingerprint
            expected_event_status
            confirm_redelivery
          ],
          **WebHookSupport::IDENTITY_PROPERTIES,
          event_id: WebHookSupport::ID_SCHEMA,
          expected_event_status: SchemaDefinition.integer(minimum: -1, maximum: 999),
          confirm_redelivery: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[pending],
          webhook_id: SchemaDefinition.integer,
          event_id: SchemaDefinition.integer,
          attempted: SchemaDefinition::BOOLEAN,
          delivery_succeeded: SchemaDefinition::BOOLEAN,
          pending: SchemaDefinition::BOOLEAN,
          event: WebHookSupport::EVENT_SCHEMA,
        )

      def self.call(arguments:, request_context:)
        redelivery =
          WebHookAdministration.redeliver(
            guardian: request_context.guardian,
            webhook_id: arguments.fetch("webhook_id"),
            event_id: arguments.fetch("event_id"),
            fingerprint: arguments.fetch("expected_destination_fingerprint"),
            expected_event_status: arguments.fetch("expected_event_status"),
            confirmations: arguments,
          )
        event = redelivery.event
        result = {
          webhook_id: event.web_hook_id,
          event_id: event.id,
          attempted: redelivery.attempted,
          delivery_succeeded: redelivery.attempted && event.status.between?(200, 299),
          event: WebHookSupport.event_json(event, event.web_hook),
        }
        result[:pending] = true unless redelivery.attempted
        ToolHelpers.text_and_structured(result)
      rescue WebHookAdministration::Failure => error
        raise ToolError, WebHookSupport.error_message(error)
      end
    end
  end
end
