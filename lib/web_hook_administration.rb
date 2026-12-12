# frozen_string_literal: true

module WebHookAdministration
  PAGE_LIMIT = 50
  NO_EXPECTED_ACTIVE = Object.new.freeze
  MAX_INSPECTION_BYTES = 65_536
  CONFIGURATION_FIELDS = %w[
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

  Page = Data.define(:entries, :has_more)
  Redelivery = Data.define(:event, :attempted)
  class Failure < StandardError
    attr_reader :code, :details

    def initialize(code, **details)
      @code = code
      @details = details
      super(code.to_s)
    end
  end

  module_function

  def find!(guardian, id)
    guardian.ensure_is_admin!
    WebHook.find_by(id:) || raise(Failure.new(:webhook_not_found))
  end

  def list(guardian:, active: nil, delivery_status: nil, offset: 0, limit: PAGE_LIMIT)
    guardian.ensure_is_admin!
    scope = WebHook.all
    scope = scope.where(active:) unless active.nil?
    if delivery_status == "disabled"
      scope = scope.where(active: false)
    elsif delivery_status.present?
      scope =
        scope.where(
          active: true,
          last_delivery_status: WebHook.last_delivery_statuses[delivery_status.to_sym],
        )
    end
    rows =
      scope
        .offset(offset)
        .limit(limit + 1)
        .preload(:web_hook_event_types, :categories, :tags, :groups)
        .to_a
    Page.new(entries: rows.first(limit), has_more: rows.length > limit)
  end

  def events(
    guardian:,
    webhook_id:,
    status: nil,
    include_content: false,
    offset: 0,
    limit: PAGE_LIMIT
  )
    hook = find!(guardian, webhook_id)
    scope =
      hook
        .web_hook_events
        .reorder(created_at: :desc, id: :desc)
        .preload(:redelivering_webhook_event)
    scope = scope.successful if status == "successful"
    scope = scope.failed if status == "failed"
    columns = %i[id web_hook_id status duration created_at]
    if include_content
      columns += [
        Arel.sql("LEFT(web_hook_events.payload, ?) AS payload", MAX_INSPECTION_BYTES + 1),
        Arel.sql(
          "LEFT(web_hook_events.response_body, ?) AS response_body",
          MAX_INSPECTION_BYTES + 1,
        ),
      ]
    end
    rows = scope.select(*columns).offset(offset).limit(limit + 1).to_a
    [hook, Page.new(entries: rows.first(limit), has_more: rows.length > limit)]
  end

  def create!(guardian:, values:, confirmations:)
    guardian.ensure_is_admin!
    confirmed!(confirmations, "confirm_external_delivery")
    hook = WebHook.new
    config = attributes(values, hook, confirmations)
    WebHook.transaction do
      hook.assign_attributes(config)
      hook.save!
      log(guardian, hook, :web_hook_create, changed_fields: config.keys)
    end
    hook
  rescue FinalDestination::SSRFDetector::LookupFailedError
    raise Failure.new(:webhook_destination_unreachable)
  end

  def update!(guardian:, webhook_id:, fingerprint:, expected_active:, values:, confirmations:)
    hook = find!(guardian, webhook_id)
    confirmed!(confirmations, "confirm_update")
    WebHook.transaction do
      lock!(hook)
      check_identity!(hook, fingerprint, expected_active:)
      config = attributes(values, hook, confirmations)
      fields = changed_fields(hook, config)
      raise Failure.new(:webhook_no_change) if fields.empty?
      hook.update!(config)
      log(guardian, hook, :web_hook_update, changed_fields: fields)
    end
    hook.reload
  rescue FinalDestination::SSRFDetector::LookupFailedError
    raise Failure.new(:webhook_destination_unreachable)
  end

  def destroy!(guardian:, webhook_id:, fingerprint:, confirmations:)
    hook = find!(guardian, webhook_id)
    confirmed!(confirmations, "confirm_delete")
    WebHook.transaction do
      lock!(hook)
      check_identity!(hook, fingerprint)
      hook.destroy!
      log(guardian, hook, :web_hook_destroy)
    end
    hook
  end

  def ping(guardian:, webhook_id:, fingerprint:, confirmations:)
    hook = find!(guardian, webhook_id)
    confirmed!(confirmations, "confirm_external_request")
    check_identity!(hook, fingerprint)
    log(guardian, hook, :web_hook_ping)
    Jobs.enqueue(
      :emit_web_hook_event,
      web_hook_id: hook.id,
      event_type: "ping",
      event_name: "ping",
      expected_destination_fingerprint: hook.destination_fingerprint,
    )
    hook
  end

  def redeliver(
    guardian:,
    webhook_id:,
    event_id:,
    fingerprint:,
    expected_event_status:,
    confirmations:
  )
    hook = find!(guardian, webhook_id)
    confirmed!(confirmations, "confirm_redelivery")
    check_identity!(hook, fingerprint)
    event = hook.web_hook_events.find_by(id: event_id)
    raise Failure.new(:webhook_event_not_found) unless event

    approval =
      if DB.transaction_open?
        {
          "user_id" => guardian.user.id,
          "webhook_id" => hook.id,
          "fingerprint" => fingerprint,
          "configuration_fingerprint" => redelivery_configuration_fingerprint(hook),
          "expected_event_status" => expected_event_status,
          "started" => false,
        }
      end
    headers, claim = claim_event!(event, expected_event_status, approved_redelivery: approval)
    return Redelivery.new(event:, attempted: false) if approval

    begin
      hook = find!(guardian, webhook_id)
      check_identity!(hook, fingerprint)
      event =
        hook.web_hook_events.find_by(id: event_id) || raise(Failure.new(:webhook_event_not_found))
      raise Failure.new(:webhook_changed) if event.status != expected_event_status

      deliver_event!(guardian, hook, event, headers)
      Redelivery.new(event:, attempted: true)
    ensure
      claim.delete
      event.association(:redelivering_webhook_event).reset
    end
  rescue JSON::ParserError
    raise Failure.new(:webhook_event_not_deliverable)
  end

  class RedeliveryOutcomeUnknown < StandardError
  end

  def reserve_admin_redeliveries(guardian:, events:)
    guardian.ensure_is_admin!

    result = { event_ids: [], in_progress_event_ids: [], uncertain_event_ids: [] }
    events.each do |event|
      classify_existing = ->(existing) do
        key = existing.outcome_unknown? ? :uncertain_event_ids : :in_progress_event_ids
        result[key] << event.id
      end
      if RedeliveringWebhookEvent.reserve(event, if_reserved: classify_existing)
        result[:event_ids] << event.id
      end
    end
    result
  end

  def redeliver_from_admin(guardian:, event:)
    guardian.ensure_is_admin!
    check_existing = ->(existing) { raise RedeliveryOutcomeUnknown if existing.outcome_unknown? }
    claim = RedeliveringWebhookEvent.reserve(event, processing: true, if_reserved: check_existing)
    return unless claim

    begin
      deliver_event!(guardian, event.web_hook, event, MultiJson.load(event.headers))
      event
    ensure
      claim.delete
      event.association(:redelivering_webhook_event).reset
    end
  end

  def deliver_approved_redelivery!(approval, hook, event)
    user = User.find_by(id: approval.fetch("user_id"))
    raise Discourse::InvalidAccess if !user&.admin? || !user.active? || user.suspended?

    if hook.id != approval.fetch("webhook_id") ||
         redelivery_configuration_fingerprint(hook) != approval.fetch("configuration_fingerprint")
      raise Failure.new(:webhook_changed)
    end
    check_identity!(hook, approval.fetch("fingerprint"))
    headers = redelivery_headers!(event, approval.fetch("expected_event_status"))
    deliver_event!(user.guardian, hook, event, headers)
  end

  def deliver_event!(guardian, hook, event, headers)
    hook.web_hook_event_types.load unless hook.wildcard_web_hook
    event.web_hook = hook
    log(guardian, hook, :web_hook_redeliver, event_id: event.id)
    WebHookEmitter.new(hook, event).emit!(headers:, body: event.payload)
  end

  def redelivery_configuration_fingerprint(hook)
    key =
      Rails.application.key_generator.generate_key(
        "webhook redelivery configuration/#{RailsMultisite::ConnectionManagement.current_db}",
      )
    OpenSSL::HMAC.hexdigest("SHA256", key, [hook.secret, hook.verify_certificate].to_json)
  end

  def claim_event!(event, expected_status, approved_redelivery:)
    headers = nil
    # older scheduler processes must leave approved redeliveries for the new dispatcher
    claim =
      RedeliveringWebhookEvent.reserve(event, processing: true, approved_redelivery:) do
        headers = redelivery_headers!(event, expected_status)
      end
    raise Failure.new(:webhook_changed) unless claim

    [headers, claim]
  rescue ActiveRecord::RecordNotFound
    raise Failure.new(:webhook_event_not_found)
  end

  def redelivery_headers!(event, expected_status)
    raise Failure.new(:webhook_changed) if event.status != expected_status

    headers = JSON.parse(event.headers.presence || "{}")
    if event.status == 0 || !headers.is_a?(Hash) ||
         headers.any? { |name, value| name.casecmp?("x-discourse-event-type") && value == "ping" }
      raise Failure.new(:webhook_event_not_deliverable)
    end
    headers
  end

  def confirmed!(confirmations, field)
    raise Failure.new(:webhook_confirmation, field:) unless confirmations[field] == true
  end

  def check_identity!(hook, fingerprint, expected_active: NO_EXPECTED_ACTIVE)
    if hook.destination_fingerprint != fingerprint ||
         (!expected_active.equal?(NO_EXPECTED_ACTIVE) && hook.active != expected_active)
      raise Failure.new(:webhook_changed)
    end
  end

  def lock!(hook)
    hook.lock!
  rescue ActiveRecord::RecordNotFound
    raise Failure.new(:webhook_not_found)
  end

  def destination_origin(hook)
    uri = URI.parse(hook.payload_url)
    return unless uri.is_a?(URI::HTTP) && uri.host.present?
    uri.class.build(host: uri.host, port: uri.port).to_s
  rescue URI::InvalidURIError, URI::InvalidComponentError
    nil
  end

  def catalog
    {
      event_types:
        WebHookEventType.active.map { |type| { id: type.id, name: type.name, group: type.group } },
      content_types: WebHook.content_types.keys,
      delivery_statuses: WebHook.last_delivery_statuses.keys.map(&:to_s),
    }
  end

  def attributes(values, web_hook, confirmations)
    result = values.slice(*CONFIGURATION_FIELDS).deep_dup
    if result.key?("payload_url")
      result["payload_url"] = validate_destination!(result["payload_url"])
      if !web_hook.new_record? && result["payload_url"] != web_hook.payload_url &&
           result.fetch("active", web_hook.active)
        confirmed!(confirmations, "confirm_external_delivery")
      end
      if URI.parse(result["payload_url"]).scheme == "http"
        confirmed!(confirmations, "confirm_insecure_http")
      end
    end
    if result.key?("content_type")
      result["content_type"] = WebHook.content_types.fetch(result["content_type"])
    end
    confirmed!(confirmations, "confirm_activate") if result["active"] == true && !web_hook.active
    if result["verify_certificate"] == false && web_hook.verify_certificate
      confirmed!(confirmations, "confirm_disable_tls_verification")
    end
    if result["wildcard_web_hook"] == true && !web_hook.wildcard_web_hook
      confirmed!(confirmations, "confirm_wildcard")
    end
    if !web_hook.new_record? && result.key?("secret") && result["secret"].blank?
      confirmed!(confirmations, "confirm_clear_secret")
    end
    wildcard = result.fetch("wildcard_web_hook", web_hook.wildcard_web_hook)
    if wildcard && (result.key?("event_type_ids") || result["wildcard_web_hook"] == true)
      event_type_ids = result.fetch("event_type_ids") { web_hook.web_hook_event_type_ids }
      raise Failure.new(:webhook_wildcard_events) if event_type_ids.present?
    end
    RELATIONSHIPS.each do |input_name, (attribute_name, class_name)|
      next unless result.key?(input_name)
      ids = result.delete(input_name)
      scope = class_name.constantize.all
      scope = scope.active if class_name == "WebHookEventType"
      if (ids - scope.where(id: ids).pluck(:id)).present?
        raise Failure.new(:webhook_unknown_selection, field: input_name)
      end
      if !web_hook.new_record? && web_hook.public_send(attribute_name).sort != ids.sort
        confirmed!(confirmations, "confirm_scope_replacement")
      end
      result[attribute_name] = ids
    end
    result
  end

  def validate_destination!(value, allow_query: true)
    uri = URI.parse(value.strip)
    valid_query = allow_query || uri.query.blank?
    unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.blank? && uri.fragment.nil? &&
             uri.port.between?(1, 65_535) && valid_query
      raise Failure.new(:webhook_invalid_destination)
    end
    uri.to_s
  rescue URI::InvalidURIError, URI::InvalidComponentError
    raise Failure.new(:webhook_invalid_destination)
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
end
