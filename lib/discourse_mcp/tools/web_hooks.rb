# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module WebHookSupport
      PAGE_LIMIT = 50
      MAX_CONTENT_LENGTH = 4_000
      MAX_INSPECTION_BYTES = 65_536
      ATTRIBUTES = %w[
        payload_url
        content_type
        secret
        active
        verify_certificate
        wildcard_web_hook
        event_type_ids
        category_ids
        tag_ids
        group_ids
      ].freeze
      RELATIONSHIPS = {
        "event_type_ids" => %w[web_hook_event_type_ids WebHookEventType],
        "category_ids" => %w[category_ids Category],
        "tag_ids" => %w[tag_ids Tag],
        "group_ids" => %w[group_ids Group],
      }.freeze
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

      def find!(guardian, id)
        guardian.ensure_is_admin!
        WebHook.find_by(id:) || raise(ToolError, I18n.t("mcp.errors.webhook_not_found"))
      end

      def confirmed!(arguments, field)
        return if arguments[field] == true
        raise ToolError, I18n.t("mcp.errors.webhook_confirmation", field:)
      end

      def check_identity!(web_hook, arguments, active: false)
        if web_hook.destination_fingerprint != arguments["expected_destination_fingerprint"] ||
             (active && web_hook.active != arguments["expected_active"])
          raise ToolError, I18n.t("mcp.errors.webhook_changed")
        end
      end

      def lock!(web_hook)
        web_hook.lock!
      rescue ActiveRecord::RecordNotFound
        raise ToolError, I18n.t("mcp.errors.webhook_not_found")
      end

      def destination_origin(web_hook)
        uri = URI.parse(web_hook.payload_url)
        return unless uri.is_a?(URI::HTTP) && uri.host.present?
        uri.class.build(host: uri.host, port: uri.port).to_s
      rescue URI::InvalidURIError, URI::InvalidComponentError
        nil
      end

      def json(web_hook)
        relationships = {
          event_type_ids: web_hook.web_hook_event_types.map(&:id),
          category_ids: web_hook.categories.map(&:id),
          tag_ids: web_hook.tags.map(&:id),
          group_ids: web_hook.groups.map(&:id),
        }
        {
          id: web_hook.id,
          destination_origin: destination_origin(web_hook),
          destination_fingerprint: web_hook.destination_fingerprint,
          content_type: WebHook.content_types[web_hook.content_type],
          last_delivery_status:
            WebHook.last_delivery_statuses[
              (
                if web_hook.active
                  web_hook.last_delivery_status
                else
                  WebHook.last_delivery_statuses[:disabled]
                end
              )
            ]&.to_s,
          active: web_hook.active,
          wildcard_web_hook: web_hook.wildcard_web_hook,
          verify_certificate: web_hook.verify_certificate,
          secret_configured: web_hook.secret.present?,
          **relationships.transform_values { |ids| ids.first(100) },
          relationships_truncated: relationships.values.any? { |ids| ids.length > 100 },
        }
      end

      def catalog
        {
          event_types:
            WebHookEventType.active.map do |type|
              { id: type.id, name: type.name, group: type.group }
            end,
          content_types: WebHook.content_types.keys,
          delivery_statuses: WebHook.last_delivery_statuses.keys.map(&:to_s),
        }
      end

      def attributes(arguments, web_hook, require_confirmation: true)
        result = arguments.slice(*ATTRIBUTES).deep_dup
        if result.key?("payload_url")
          result["payload_url"] = validate_destination!(result["payload_url"])
          if require_confirmation && !web_hook.new_record? &&
               result["payload_url"] != web_hook.payload_url &&
               result.fetch("active", web_hook.active)
            confirmed!(arguments, "confirm_external_delivery")
          end
          if require_confirmation && URI.parse(result["payload_url"]).scheme == "http"
            confirmed!(arguments, "confirm_insecure_http")
          end
        end
        if result.key?("content_type")
          result["content_type"] = WebHook.content_types.fetch(result["content_type"])
        end
        if require_confirmation && result["active"] == true && !web_hook.active
          confirmed!(arguments, "confirm_activate")
        end
        if require_confirmation && result["verify_certificate"] == false &&
             web_hook.verify_certificate
          confirmed!(arguments, "confirm_disable_tls_verification")
        end
        if require_confirmation && result["wildcard_web_hook"] == true &&
             !web_hook.wildcard_web_hook
          confirmed!(arguments, "confirm_wildcard")
        end
        if require_confirmation && !web_hook.new_record? && result.key?("secret") &&
             result["secret"].blank?
          confirmed!(arguments, "confirm_clear_secret")
        end
        wildcard = result.fetch("wildcard_web_hook", web_hook.wildcard_web_hook)
        if wildcard && (result.key?("event_type_ids") || result["wildcard_web_hook"] == true)
          event_type_ids = result.fetch("event_type_ids") { web_hook.web_hook_event_type_ids }
          raise ToolError, I18n.t("mcp.errors.webhook_wildcard_events") if event_type_ids.present?
        end
        RELATIONSHIPS.each do |input_name, (attribute_name, class_name)|
          next unless result.key?(input_name)
          ids = result.delete(input_name)
          scope = class_name.constantize.all
          scope = scope.active if class_name == "WebHookEventType"
          if (ids - scope.where(id: ids).pluck(:id)).present?
            raise ToolError, I18n.t("mcp.errors.webhook_unknown_selection", field: input_name)
          end
          if require_confirmation && !web_hook.new_record? &&
               web_hook.public_send(attribute_name).sort != ids.sort
            confirmed!(arguments, "confirm_scope_replacement")
          end
          result[attribute_name] = ids
        end
        result
      end

      def validate_destination!(value)
        uri = URI.parse(value.strip)
        unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.blank? &&
                 uri.fragment.nil? && uri.port.between?(1, 65_535)
          raise ToolError, I18n.t("mcp.errors.webhook_invalid_destination")
        end
        uri.to_s
      rescue URI::InvalidURIError, URI::InvalidComponentError
        raise ToolError, I18n.t("mcp.errors.webhook_invalid_destination")
      end

      def changed_fields(web_hook, attributes)
        attributes.keys.select do |name|
          value = web_hook.public_send(name)
          name == "secret" ||
            (value.is_a?(Array) ? value.sort != attributes[name].sort : value != attributes[name])
        end
      end

      def log(guardian, web_hook, action, changed_fields: [], event_id: nil)
        StaffActionLogger.new(guardian.user).log_web_hook_operation(
          web_hook,
          action:,
          destination_origin: destination_origin(web_hook),
          destination_fingerprint: web_hook.destination_fingerprint,
          changed_fields:,
          event_id:,
        )
      end

      def event_json(event, web_hook, include_content: false, content_limit: 1_000)
        result = {
          id: event.id,
          webhook_id: event.web_hook_id,
          status: event.status,
          duration_ms: event.duration.to_i,
          created_at: event.created_at&.iso8601,
          redelivering: event.redelivering_webhook_event.present?,
        }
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

      def preview(value, web_hook, limit)
        if value.blank? || value.bytesize > MAX_INSPECTION_BYTES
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
        ToolHelpers.text_and_structured(list!(arguments, guardian: request_context.guardian))
      end

      def self.list!(arguments, guardian:)
        guardian.ensure_is_admin!
        scope = WebHook.all
        scope = scope.where(active: arguments["active"]) if arguments.key?("active")
        if status = arguments["delivery_status"]
          scope =
            (
              if status == "disabled"
                scope.where(active: false)
              else
                scope.where(
                  active: true,
                  last_delivery_status: WebHook.last_delivery_statuses[status.to_sym],
                )
              end
            )
        end
        limit = arguments.fetch("limit", WebHookSupport::PAGE_LIMIT)
        offset = arguments.fetch("offset", 0)
        hooks =
          scope
            .offset(offset)
            .limit(limit + 1)
            .preload(:web_hook_event_types, :categories, :tags, :groups)
            .to_a
        has_more = hooks.length > limit
        result = {
          webhooks: hooks.first(limit).map { |hook| WebHookSupport.json(hook) },
          has_more:,
          next_offset: has_more ? offset + limit : nil,
        }
        result[:catalog] = WebHookSupport.catalog if arguments["include_catalog"]
        result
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
        ToolHelpers.text_and_structured(read!(arguments, guardian: request_context.guardian))
      end

      def self.read!(arguments, guardian:)
        hook = WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
        result = { webhook: WebHookSupport.json(hook) }
        result[:catalog] = WebHookSupport.catalog if arguments["include_catalog"]
        result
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
        ToolHelpers.text_and_structured(
          list!(arguments, guardian: request_context.guardian) do
            WebHookSupport.confirmed!(arguments, "confirm_sensitive_content")
            # Delivery bodies can contain private messages without a reliable payload discriminator.
            request_context.ensure_scopes!([Scopes::PRIVATE_MESSAGES_READ])
          end,
        )
      end

      # Content is only included when the caller passes a block that allows it.
      def self.list!(arguments, guardian:)
        hook = WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
        include_content = block_given? && arguments.fetch("include_content", false)
        yield if include_content
        events =
          hook
            .web_hook_events
            .reorder(created_at: :desc, id: :desc)
            .preload(:redelivering_webhook_event)
        events = events.successful if arguments["status"] == "successful"
        events = events.failed if arguments["status"] == "failed"
        columns = %i[id web_hook_id status duration created_at]
        if include_content
          columns += [
            Arel.sql(
              "LEFT(web_hook_events.payload, ?) AS payload",
              WebHookSupport::MAX_INSPECTION_BYTES + 1,
            ),
            Arel.sql(
              "LEFT(web_hook_events.response_body, ?) AS response_body",
              WebHookSupport::MAX_INSPECTION_BYTES + 1,
            ),
          ]
        end
        limit = arguments.fetch("limit", WebHookSupport::PAGE_LIMIT)
        offset = arguments.fetch("offset", 0)
        rows = events.select(*columns).offset(offset).limit(limit + 1).to_a
        has_more = rows.length > limit
        {
          webhook_id: hook.id,
          events:
            rows
              .first(limit)
              .map do |event|
                WebHookSupport.event_json(
                  event,
                  hook,
                  include_content:,
                  content_limit: arguments.fetch("content_limit", 1_000),
                )
              end,
          has_more:,
          next_offset: has_more ? offset + limit : nil,
        }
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
        ToolHelpers.text_and_structured(create!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:, require_confirmation: false)
        guardian.ensure_is_admin!
        WebHookSupport.confirmed!(arguments, "confirm_external_delivery") if require_confirmation
        hook = WebHook.new
        attributes = WebHookSupport.attributes(arguments, hook, require_confirmation:)
        hook.assign_attributes(attributes)
        raise ToolError, hook.errors.full_messages.to_sentence unless hook.valid?
        attributes
      rescue FinalDestination::SSRFDetector::LookupFailedError
        raise ToolError, I18n.t("mcp.errors.webhook_destination_unreachable")
      end

      def self.create!(arguments, guardian:, require_confirmation: true)
        guardian.ensure_is_admin!
        WebHookSupport.confirmed!(arguments, "confirm_external_delivery") if require_confirmation
        hook = WebHook.new
        attributes = WebHookSupport.attributes(arguments, hook, require_confirmation:)
        WebHook.transaction(requires_new: true) do
          hook.assign_attributes(attributes)
          hook.save!
          WebHookSupport.log(guardian, hook, :web_hook_create, changed_fields: attributes.keys)
        end
        { webhook: WebHookSupport.json(hook) }
      rescue ActiveRecord::RecordInvalid => e
        raise ToolError, e.record.errors.full_messages.to_sentence
      rescue FinalDestination::SSRFDetector::LookupFailedError
        raise ToolError, I18n.t("mcp.errors.webhook_destination_unreachable")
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
        ToolHelpers.text_and_structured(update!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:, require_confirmation: false)
        hook = WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
        if require_confirmation
          WebHookSupport.confirmed!(arguments, "confirm_update")
          WebHookSupport.check_identity!(hook, arguments, active: true)
        end
        attributes = WebHookSupport.attributes(arguments, hook, require_confirmation:)
        fields = WebHookSupport.changed_fields(hook, attributes)
        raise ToolError, I18n.t("mcp.errors.webhook_no_change") if fields.empty?
        # Validate on an unpersisted copy so HABTM setters never write join rows before approval.
        candidate = hook.dup
        candidate.web_hook_event_type_ids = hook.web_hook_event_type_ids
        candidate.assign_attributes(attributes)
        candidate.clear_attribute_changes([:payload_url]) unless attributes.key?("payload_url")
        raise ToolError, candidate.errors.full_messages.to_sentence unless candidate.valid?
        [hook, attributes]
      rescue FinalDestination::SSRFDetector::LookupFailedError
        raise ToolError, I18n.t("mcp.errors.webhook_destination_unreachable")
      end

      def self.update!(arguments, guardian:, require_confirmation: true)
        hook = WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
        WebHookSupport.confirmed!(arguments, "confirm_update") if require_confirmation
        WebHook.transaction(requires_new: true) do
          WebHookSupport.lock!(hook)
          WebHookSupport.check_identity!(hook, arguments, active: true) if require_confirmation
          attributes = WebHookSupport.attributes(arguments, hook, require_confirmation:)
          fields = WebHookSupport.changed_fields(hook, attributes)
          raise ToolError, I18n.t("mcp.errors.webhook_no_change") if fields.empty?
          hook.update!(attributes)
          WebHookSupport.log(guardian, hook, :web_hook_update, changed_fields: fields)
        end
        { webhook: WebHookSupport.json(hook.reload) }
      rescue ActiveRecord::RecordInvalid => e
        raise ToolError, e.record.errors.full_messages.to_sentence
      rescue FinalDestination::SSRFDetector::LookupFailedError
        raise ToolError, I18n.t("mcp.errors.webhook_destination_unreachable")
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
        ToolHelpers.text_and_structured(delete!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
      end

      def self.delete!(arguments, guardian:, require_confirmation: true)
        hook = check!(arguments, guardian:)
        WebHookSupport.confirmed!(arguments, "confirm_delete") if require_confirmation
        WebHook.transaction(requires_new: true) do
          WebHookSupport.lock!(hook)
          WebHookSupport.check_identity!(hook, arguments) if require_confirmation
          hook.destroy!
          WebHookSupport.log(guardian, hook, :web_hook_destroy)
        end
        { deleted: true, webhook_id: hook.id }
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
        ToolHelpers.text_and_structured(ping!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
      end

      def self.ping!(arguments, guardian:, require_confirmation: true)
        hook = check!(arguments, guardian:)
        WebHookSupport.confirmed!(arguments, "confirm_external_request") if require_confirmation
        WebHookSupport.check_identity!(hook, arguments) if require_confirmation
        WebHookSupport.log(guardian, hook, :web_hook_ping)
        Jobs.enqueue(
          :emit_web_hook_event,
          web_hook_id: hook.id,
          event_type: "ping",
          event_name: "ping",
          expected_destination_fingerprint: hook.destination_fingerprint,
        )
        { webhook_id: hook.id, enqueued: true, delivery_succeeded: nil }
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
          webhook_id: SchemaDefinition.integer,
          event_id: SchemaDefinition.integer,
          attempted: SchemaDefinition::BOOLEAN,
          delivery_succeeded: SchemaDefinition::BOOLEAN,
          event: WebHookSupport::EVENT_SCHEMA,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(redeliver!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        hook = WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
        event = hook.web_hook_events.find_by(id: arguments.fetch("event_id"))
        raise ToolError, I18n.t("mcp.errors.webhook_event_not_found") unless event
        if RedeliveringWebhookEvent.exists?(web_hook_event_id: event.id)
          raise ToolError, I18n.t("mcp.errors.webhook_changed")
        end
        headers = JSON.parse(event.headers.presence || "{}")
        if event.status == 0 || !headers.is_a?(Hash) ||
             headers.any? { |name, value|
               name.casecmp?("x-discourse-event-type") && value == "ping"
             }
          raise ToolError, I18n.t("mcp.errors.webhook_event_not_deliverable")
        end
        [hook, event]
      rescue JSON::ParserError
        raise ToolError, I18n.t("mcp.errors.webhook_event_not_deliverable")
      end

      def self.enqueue_redelivery!(arguments, guardian:)
        hook = WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
        event = hook.web_hook_events.find_by(id: arguments.fetch("event_id"))
        raise ToolError, I18n.t("mcp.errors.webhook_event_not_found") unless event

        WebHookEvent.transaction(requires_new: true) do
          event.with_lock do
            headers = JSON.parse(event.headers.presence || "{}")
            if RedeliveringWebhookEvent.exists?(web_hook_event_id: event.id)
              raise ToolError, I18n.t("mcp.errors.webhook_changed")
            end
            if event.status == 0 || !headers.is_a?(Hash) ||
                 headers.any? { |name, value|
                   name.casecmp?("x-discourse-event-type") && value == "ping"
                 }
              raise ToolError, I18n.t("mcp.errors.webhook_event_not_deliverable")
            end
            RedeliveringWebhookEvent.create!(web_hook_event_id: event.id, processing: false)
            WebHookSupport.log(guardian, hook, :web_hook_redeliver, event_id: event.id)
          end
        end

        { webhook_id: hook.id, event_id: event.id, enqueued: true }
      rescue ActiveRecord::RecordNotFound
        raise ToolError, I18n.t("mcp.errors.webhook_event_not_found")
      rescue JSON::ParserError
        raise ToolError, I18n.t("mcp.errors.webhook_event_not_deliverable")
      end

      def self.redeliver!(arguments, guardian:, require_confirmation: true)
        hook = WebHookSupport.find!(guardian, arguments.fetch("webhook_id"))
        WebHookSupport.confirmed!(arguments, "confirm_redelivery") if require_confirmation
        WebHookSupport.check_identity!(hook, arguments) if require_confirmation
        event = hook.web_hook_events.find_by(id: arguments.fetch("event_id"))
        raise ToolError, I18n.t("mcp.errors.webhook_event_not_found") unless event
        headers, claim =
          begin
            event.with_lock do
              headers = JSON.parse(event.headers.presence || "{}")
              if (require_confirmation && event.status != arguments["expected_event_status"]) ||
                   RedeliveringWebhookEvent.exists?(web_hook_event_id: event.id)
                raise ToolError, I18n.t("mcp.errors.webhook_changed")
              end
              if event.status == 0 || !headers.is_a?(Hash) ||
                   headers.any? { |name, value|
                     name.casecmp?("x-discourse-event-type") && value == "ping"
                   }
                raise ToolError, I18n.t("mcp.errors.webhook_event_not_deliverable")
              end
              [
                headers,
                RedeliveringWebhookEvent.create!(web_hook_event_id: event.id, processing: true),
              ]
            end
          rescue ActiveRecord::RecordNotFound
            raise ToolError, I18n.t("mcp.errors.webhook_event_not_found")
          end
        begin
          # Keep result persistence bound to the same parent snapshot as the outbound request.
          hook.web_hook_event_types.load unless hook.wildcard_web_hook
          event.web_hook = hook
          WebHookSupport.log(guardian, hook, :web_hook_redeliver, event_id: event.id)
          WebHookEmitter.new(hook, event).emit!(headers:, body: event.payload)
        ensure
          RedeliveringWebhookEvent.where(id: claim.id).delete_all
          event.association(:redelivering_webhook_event).reset
        end
        {
          webhook_id: hook.id,
          event_id: event.id,
          attempted: true,
          delivery_succeeded: event.status.between?(200, 299),
          event: WebHookSupport.event_json(event, hook),
        }
      rescue JSON::ParserError
        raise ToolError, I18n.t("mcp.errors.webhook_event_not_deliverable")
      end
    end
  end
end
