# frozen_string_literal: true

class Admin::ApiController < Admin::AdminController
  # Note: in the REST API, ApiKeys are referred to simply as "key"
  # If we used "api_key", then our user provider would try to use the value for authentication

  class InvalidAllowedIps < StandardError
  end
  private_constant :InvalidAllowedIps

  rescue_from InvalidAllowedIps do |e|
    render_json_error(e.message, type: :invalid_parameters, status: 400)
  end

  INDEX_LIMIT = 50
  SORTABLE_COLUMNS = %w[created_at last_used_at].freeze
  ORDER_CLAUSES = {
    ["created_at", false] =>
      "(revoked_at IS NOT NULL) ASC, created_at DESC, revoked_at DESC NULLS FIRST, id DESC",
    ["created_at", true] =>
      "(revoked_at IS NOT NULL) ASC, created_at ASC, revoked_at DESC NULLS FIRST, id ASC",
    ["last_used_at", false] =>
      "(revoked_at IS NOT NULL) ASC, last_used_at DESC NULLS LAST, revoked_at DESC NULLS FIRST, id DESC",
    ["last_used_at", true] =>
      "(revoked_at IS NOT NULL) ASC, last_used_at ASC NULLS FIRST, revoked_at DESC NULLS FIRST, id ASC",
  }.freeze
  AUDIT_FILTERS = %i[created_by_id created_from created_through].freeze
  KEY_FILTERS = %i[username uses_default created_by_id created_from created_through].freeze
  MAX_ERROR_ENTRY_LENGTH = 64
  private_constant :AUDIT_FILTERS, :KEY_FILTERS, :MAX_ERROR_ENTRY_LENGTH

  def index
    offset = (params[:offset] || 0).to_i
    limit = fetch_limit_from_params(default: INDEX_LIMIT, max: INDEX_LIMIT)

    order = params[:order].presence
    raise Discourse::InvalidParameters.new(:order) if order && !SORTABLE_COLUMNS.include?(order)
    asc = params[:asc].to_s == "true"

    filters = normalized_key_filters(params)
    audit = audit_conditions(filters)
    keys = ApiKey.where(hidden: false)
    keys = keys.using_default_ips if filters[:uses_default]
    if username = filters[:username]
      keys = keys.where(user_id: User.where(username_lower: User.normalize_username(username)))
    end
    keys = keys.where(audit) if audit

    metadata = {}
    if filters.keys == [:uses_default]
      counts = ApiKey.default_ip_key_counts
      metadata[:total_keys_using_default] = counts[:total]
      total = counts[:visible]
    else
      total = keys.count
    end

    page =
      keys
        .includes(:user, :created_by)
        .order(Arel.sql(ORDER_CLAUSES.fetch([order || "created_at", asc])))
        .offset(offset)
        .limit(limit)

    render_json_dump(
      **metadata,
      keys: serialize_data(page, BasicApiKeySerializer),
      offset: offset,
      limit: limit,
      total_rows_keys: total,
      load_more_keys:
        if limit.positive? && offset + limit < total
          admin_keys_path(
            **{
              order: order,
              asc: asc ? true : nil,
              limit: limit,
              offset: offset + limit,
              format: :json,
            }.compact,
            **filters,
          )
        end,
    )
  end

  def show
    api_key = ApiKey.includes(:api_key_scopes).find(params[:id])
    render_serialized(api_key, ApiKeySerializer, root: "key")
  end

  def scopes
    scopes =
      ApiKeyScope
        .scope_mappings
        .sort_by { |resource, _| resource.to_s }
        .reduce({}) do |memo, (resource, actions)|
          memo.tap do |m|
            m[resource] = actions.map do |k, v|
              {
                scope_id: "#{resource}:#{k}",
                key: k,
                name: k.to_s.gsub("_", " "),
                params: ApiKeyScope.restrictable_parameters(v),
                urls: v[:urls],
              }
            end
          end
        end

    render json: {
             scopes: scopes,
             default_allowed_ips: ApiKey.formatted_default_allowed_ips,
             default_allowed_ips_invalid: ApiKey.default_allowed_ips_invalid?,
           }
  end

  def update
    attrs = update_params
    api_key =
      ApiKey.transaction do
        key = ApiKey.lock.find(params[:id])
        if key.update(attrs)
          log_api_key(key, UserHistory.actions[:api_key_update], changes: loggable_changes(key))
        end
        key
      end
    return render_json_error(api_key) if api_key.errors.any?

    render_serialized(api_key, ApiKeySerializer, root: "key")
  end

  def destroy
    api_key = ApiKey.find(params[:id])
    ApiKey.transaction do
      api_key.destroy
      log_api_key(api_key, UserHistory.actions[:api_key_destroy])
    end
    render json: success_json
  end

  def create
    nonce = params[:second_factor_nonce].presence
    intent = run_second_factor!(SecondFactor::Actions::CreateApiKey).data if nonce
    key = intent ? confirmed_key(intent) : proposed_key
    api_key =
      ApiKey.with_authorized_target!(guardian, key.user_id) do |target, actor|
        key.user = target
        key.created_by = actor
        if key.valid?
          if !intent && SecondFactor::Actions::CreateApiKey.privileged_target?(target)
            confirm_key_creation!(key)
          end
          key.save!
          log_api_key(key, UserHistory.actions[:api_key_create], changes: loggable_changes(key))
        end
        key
      end
    return render_json_error(api_key) if api_key.new_record?

    response.headers["Cache-Control"] = "no-store"
    if intent
      render json: {
               generated_api_key: api_key.key,
               key: serialize_data(api_key, ApiKeySerializer, root: false),
             }
    else
      render_serialized(api_key, ApiKeySerializer, root: "key")
    end
  end

  def undo_revoke_key
    original = ApiKey.find(params[:id])
    nonce = params[:second_factor_nonce].presence
    action_data = { key_id: original.id }
    intent = run_second_factor!(SecondFactor::Actions::RestoreApiKey, action_data:).data if nonce
    target_id = intent ? intent.fetch(:user_id) : original.user_id

    api_key =
      ApiKey.with_authorized_target!(guardian, target_id) do |target, actor|
        key = ApiKey.lock.find(original.id)
        raise Discourse::InvalidAccess if key.user_id != target_id
        if intent
          unless key.id == intent.fetch(:key_id) &&
                   key.revoked_at&.utc&.iso8601(6) == intent.fetch(:revoked_at)
            raise Discourse::InvalidAccess
          end
        elsif key.revoked_at && SecondFactor::Actions::CreateApiKey.privileged_target?(target)
          confirm_key_restore!(key, actor)
        end
        if key.revoked_at
          key.update!(revoked_at: nil)
          log_api_key_restore(key)
        end
        key
      end
    if intent
      render json: success_json.merge(redirect_url: intent.fetch(:redirect_url))
    else
      render_serialized(api_key, ApiKeySerializer)
    end
  end

  def revoke_key
    api_key = ApiKey.find_by(id: params[:id])
    raise Discourse::NotFound if api_key.blank?

    ApiKey.transaction do
      api_key.update(revoked_at: Time.zone.now)
      log_api_key_revoke(api_key)
    end
    render_serialized(api_key, ApiKeySerializer)
  end

  private

  def normalized_key_filters(parameters)
    KEY_FILTERS.each_with_object({}) do |name, filters|
      value = parameters[name]
      next if value.nil?
      value = value.to_s if name == :created_by_id && value.is_a?(Integer)
      value = value.to_s if name == :uses_default && [true, false].include?(value)
      raise Discourse::InvalidParameters.new(name) unless value.is_a?(String)
      value = value.strip
      next if value.empty? || (name == :uses_default && value == "false")
      raise Discourse::InvalidParameters.new(name) if name == :uses_default && value != "true"
      filters[name] = value
    end
  end

  def audit_conditions(filters)
    return if filters.slice(*AUDIT_FILTERS).empty?

    creator = filters[:created_by_id].to_s
    unless creator.match?(/\A-\d{1,10}\z/) && (-2_147_483_648..-1).cover?(creator.to_i)
      raise Discourse::InvalidParameters.new(:created_by_id)
    end

    from = audit_timestamp(filters, :created_from)
    through = audit_timestamp(filters, :created_through)
    { created_by_id: creator.to_i, created_at: from..through }
  end

  def audit_timestamp(filters, key)
    Time.iso8601(filters[key].to_s)
  rescue ArgumentError
    raise Discourse::InvalidParameters.new(key)
  end

  def proposed_key
    attributes = update_params
    validate_read_only_scopes!
    key = ApiKey.new(attributes)
    key.created_by = current_user
    key.scope_mode = params.dig(:key, :scope_mode)
    key.expires_at = requested_expiry
    key.api_key_scopes =
      ApiKeyScope.build_from_params(
        params.require(:key)[:scopes].to_a.map { |scope| scope.try(:to_unsafe_h) || scope },
      )
    if username = params.require(:key).permit(:username)[:username].presence
      key.user_id = User.where(username_lower: User.normalize_username(username)).pick(:id)
      raise Discourse::NotFound if !key.user_id
    end
    key
  end

  def requested_expiry
    value = params.dig(:key, :expires_at)
    return if value.nil? || value == ""
    if !value.is_a?(String) || !value.match?(/(?:Z|[+-]\d{2}:\d{2})\z/)
      raise Discourse::InvalidParameters.new(:expires_at)
    end
    Time.iso8601(value)
  rescue ArgumentError
    raise Discourse::InvalidParameters.new(:expires_at)
  end

  def confirm_key_creation!(key)
    run_second_factor!(
      SecondFactor::Actions::CreateApiKey,
      target_user: key.created_by,
      action_data: {
        intent: {
          user_id: key.user_id,
          description: key.description,
          scope_mode: key.scope_mode,
          expires_at: key.expires_at&.utc&.iso8601(6),
          allowed_ips: Array(key.allowed_ips).map { |ip| ApiKey.format_ip(ip) },
          allowed_ips_include_default: key.allowed_ips_include_default,
          scopes:
            key.api_key_scopes.map do |scope|
              scope.attributes.slice("resource", "action", "allowed_parameters")
            end,
        },
        username: key.user&.username,
        expires_at: key.expires_at,
        redirect_url: path("/admin/features/developers/api-keys/api-keys/new"),
      },
    )
  end

  def confirm_key_restore!(key, actor)
    redirect_url = path("/admin/features/developers/api-keys/api-keys/#{key.id}")
    if params[:return_to] == "list"
      redirect_url = path("/admin/features/developers/api-keys/api-keys")
      if params[:filters].is_a?(ActionController::Parameters)
        filters = normalized_key_filters(params[:filters])
        audit_conditions(filters)
        redirect_url = "#{redirect_url}?#{filters.to_query}" if filters.present?
      end
    end
    run_second_factor!(
      SecondFactor::Actions::RestoreApiKey,
      target_user: actor,
      action_data: {
        key_id: key.id,
        truncated_key: key.truncated_key,
        intent: {
          key_id: key.id,
          user_id: key.user_id,
          revoked_at: key.revoked_at.utc.iso8601(6),
          redirect_url:,
        },
      },
    )
  end

  def confirmed_key(intent)
    key = ApiKey.new(created_by: current_user, **intent.slice(:description, :scope_mode))
    key.allowed_ips = intent.fetch(:allowed_ips)
    key.allowed_ips_include_default = intent.fetch(:allowed_ips_include_default)
    key.user_id = intent.fetch(:user_id)
    key.expires_at = Time.iso8601(intent[:expires_at]) if intent[:expires_at]
    key.api_key_scopes = intent.fetch(:scopes).map { |scope| ApiKeyScope.new(scope) }
    key
  end

  def validate_read_only_scopes!
    return if params.dig(:key, :scope_mode) != "read_only"

    raise Discourse::InvalidParameters if params.dig(:key, :scopes).blank?
  end

  def update_params
    permitted_params = params.permit(key: [:description])[:key]
    raise Discourse::InvalidParameters unless permitted_params

    permitted_params.merge!(parse_allowed_ips) if params[:key].key?(:allowed_ips)

    permitted_params
  end

  # Only an explicit [] should block every address; reject accidental blanks.
  def parse_allowed_ips
    raw = params.dig(:key, :allowed_ips)
    if raw.is_a?(String)
      entries = raw.split(/[\s,|]+/).reject(&:empty?)
      raise InvalidAllowedIps, I18n.t("admin.api.errors.blank_allowed_ip") if entries.empty?
    elsif raw.is_a?(Array) && raw.all?(String)
      entries = raw.map(&:strip)
      raise InvalidAllowedIps, I18n.t("admin.api.errors.blank_allowed_ip") if entries.any?(&:empty?)
    else
      raise InvalidAllowedIps, I18n.t("admin.api.errors.invalid_allowed_ips")
    end

    defaults, ips = entries.partition { |entry| entry.casecmp?(ApiKey::DEFAULT_ALLOWED_IPS_TOKEN) }
    addresses = ips.map { |ip| IpListSettingValidator.parse(ip) || raise_invalid_allowed_ip!(ip) }
    { allowed_ips: addresses.uniq, allowed_ips_include_default: defaults.any? }
  end

  def raise_invalid_allowed_ip!(entry)
    safe_entry = entry.gsub(/[\p{Cc}\p{Cf}]+/, " ").strip.truncate(MAX_ERROR_ENTRY_LENGTH)
    raise InvalidAllowedIps, I18n.t("admin.api.errors.invalid_allowed_ips") if safe_entry.empty?

    raise InvalidAllowedIps, I18n.t("admin.api.errors.invalid_allowed_ip", entry: safe_entry)
  end

  # Logs the ACL as admins write it (entries plus the "default" token)
  # rather than raw columns, where IPAddr#inspect would end up in the log.
  def loggable_changes(api_key)
    changes = api_key.saved_changes.dup
    if changes.delete("allowed_ips_include_default") || changes.key?("allowed_ips")
      previous =
        ApiKey.format_acl(
          api_key.allowed_ips_before_last_save,
          api_key.allowed_ips_include_default_before_last_save,
          invalid: "invalid",
        )
      changes["allowed_ips"] = [previous.join(", "), api_key.allowed_ips_acl.join(", ")]
    end
    changes
  end

  def log_api_key(*args)
    StaffActionLogger.new(current_user).log_api_key(*args)
  end

  def log_api_key_revoke(*args)
    StaffActionLogger.new(current_user).log_api_key_revoke(*args)
  end

  def log_api_key_restore(*args)
    StaffActionLogger.new(current_user).log_api_key_restore(*args)
  end
end
