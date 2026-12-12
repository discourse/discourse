# frozen_string_literal: true

module SiteSettingAdministration
  CREDENTIAL_NAME =
    /(?:\A|_)(?:secret|token|password|passphrase|private_key|pem|access_keys?|api_keys?|credentials?)(?:\z|_)/i
  POLICY_VALUE_TYPES = %w[
    bool
    integer
    float
    time
    date
    datetime
    enum
    locale_enum
    group
    group_list
    category
    category_list
    topic
    file_size_restriction
  ].freeze
  PUBLIC_SCOPE_SETTINGS = %w[
    allow_user_api_key_scopes
    allow_user_api_key_client_scopes
    openid_connect_token_scope
  ].freeze
  UNSUPPORTED_TYPES = %w[upload uploaded_image_list uploaded-image-list objects].freeze
  UPDATE_POLICIES = %i[
    settings_are_not_deprecated
    settings_are_unshadowed_globally
    settings_are_visible
    settings_are_configurable
  ].freeze
  OMITTED = Object.new.freeze
  Page = Data.define(:definitions, :total, :has_more)
  Change = Data.define(:before, :after)

  class Failure < StandardError
    attr_reader :code, :details

    def initialize(code = nil, message: nil, **details)
      @code = code
      @details = details
      super(message)
    end
  end

  module_function

  def list(
    guardian:,
    categories: nil,
    plugin: nil,
    names: nil,
    overridden_only: false,
    offset: 0,
    limit: 100
  )
    guardian.ensure_is_admin!
    offset = Discourse::Utils.exact_integer(offset)
    unless offset&.between?(0, 9_223_372_036_854_775_807)
      raise Discourse::InvalidParameters.new(:offset)
    end

    requested_names = Array(names).to_set
    rows =
      definitions(categories:, plugin:, names:).select do |setting|
        requested_names.empty? || requested_names.include?(setting[:setting].to_s)
      end
    rows.select! { |setting| overridden?(setting) } if overridden_only
    page = rows.slice(offset, limit) || []
    Page.new(definitions: page, total: rows.length, has_more: offset + page.length < rows.length)
  end

  def blocked?(setting)
    setting[:secret] || credential_name?(setting[:setting], type: setting[:type])
  end

  def credential_name?(name, type:)
    name = name.to_s
    return true if name == "invite_code"
    return false if POLICY_VALUE_TYPES.include?(type.to_s) || PUBLIC_SCOPE_SETTINGS.include?(name)

    name.match?(CREDENTIAL_NAME)
  end

  def unsupported_type?(setting)
    setting[:themeable] == true || UNSUPPORTED_TYPES.include?(setting[:type].to_s)
  end

  def overridden?(setting)
    setting[:value].to_s != setting[:default].to_s
  end

  def change!(
    guardian:,
    setting_name:,
    operation:,
    expected_current_value:,
    value: OMITTED,
    confirm_required_setting: false
  )
    guardian.ensure_is_admin!
    setting = writable_setting!(setting_name)

    expected_values = check_dependencies!(setting)
    if normalize(expected_current_value) != normalize(setting[:value])
      raise Failure.new(:site_setting_conflict)
    end
    if setting[:requires_confirmation].present? && !confirm_required_setting
      raise Failure.new(:site_setting_confirmation_required)
    end

    case operation
    when "set"
      raise Failure.new(:site_setting_value_required) if value.equal?(OMITTED)
    when "reset_to_default"
      raise Failure.new(:site_setting_value_forbidden) unless value.equal?(OMITTED)
      value = setting[:default]
    else
      raise Discourse::InvalidParameters.new(:operation)
    end
    raise Failure.new(:site_setting_no_change) if normalize(value) == normalize(setting[:value])

    yield value if block_given?
    update!(
      guardian,
      setting_name,
      value,
      expected_values: expected_values.merge(setting_name => setting[:value]),
    )
    after = exact_setting(setting_name)
    raise Failure.new(:site_setting_verification_failed) if after.blank?
    if normalize(after[:value]) == normalize(setting[:value])
      raise Failure.new(:site_setting_no_change)
    end

    Change.new(before: setting, after:)
  end

  def writable_setting!(name)
    setting = exact_setting(name)
    raise Failure.new(:site_setting_not_found) if setting.blank?
    raise Failure.new(:site_setting_sensitive) if blocked?(setting)
    raise Failure.new(:site_setting_type_unsupported) if unsupported_type?(setting)

    setting
  end

  def definitions(categories: nil, plugin: nil, names: nil, include_hidden: false)
    SiteSetting.all_settings(
      include_hidden:,
      filter_categories: categories,
      filter_plugin: plugin,
      filter_names: names,
    )
  end

  def exact_setting(name)
    definitions(names: [name]).reverse.find { |setting| setting[:setting].to_s == name }
  end

  def normalize(value)
    case value
    when Array
      value.map(&:to_s).join("|")
    when TrueClass
      "true"
    when FalseClass
      "false"
    else
      value.to_s
    end
  end

  def check_dependencies!(setting)
    dependencies = Array(setting[:depends_on]).map(&:to_s)
    return {} if dependencies.empty?

    definitions_by_name =
      definitions(names: dependencies, include_hidden: true).index_by { |item| item[:setting].to_s }
    allowed_values = setting[:depends_on_values].is_a?(Hash) ? setting[:depends_on_values] : {}
    unsatisfied =
      dependencies.reject do |name|
        definition = definitions_by_name[name]
        next false if definition.blank?

        allowed = allowed_values[name] || allowed_values[name.to_sym]
        if allowed
          Array(allowed).map(&:to_s).include?(definition[:value].to_s)
        else
          %w[true 1 yes].include?(definition[:value].to_s.downcase)
        end
      end
    if unsatisfied.present?
      raise Failure.new(:site_setting_dependency, settings: unsatisfied.join(", "))
    end

    dependencies.to_h { |name| [name, definitions_by_name.fetch(name)[:value]] }
  end

  def update!(guardian, setting_name, value, expected_values:)
    result =
      SiteSetting::Update.call(
        guardian:,
        params: {
          settings: [
            { setting_name:, value: value.is_a?(Array) ? value.map(&:to_s).join("|") : value },
          ],
        },
        options: {
          expected_values:,
        },
      )
    return if result.success?

    if result["result.try.default"]&.exception.is_a?(SiteSetting::Update::Conflict)
      raise Failure.new(:site_setting_conflict)
    end

    message = update_error(result)
    raise Failure.new(message ? nil : :site_setting_update_failed, message:)
  rescue Discourse::InvalidParameters => error
    raise Failure.new(message: error.message)
  end

  def update_error(result)
    contract = result["result.contract.default"]
    return contract.errors.full_messages.to_sentence if contract&.failure?

    UPDATE_POLICIES.each do |policy_name|
      policy = result["result.policy.#{policy_name}"]
      return policy.reason if policy&.failure? && policy.reason.present?
    end
    result["result.step.save"]&.exception&.message.presence
  end
end
