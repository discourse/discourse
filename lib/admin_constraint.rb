# frozen_string_literal: true

class AdminConstraint
  def initialize(options = {})
    @require_master = options[:require_master]
    @reject_api_keys = options[:reject_api_keys]
  end

  def matches?(request)
    return false if @require_master && RailsMultisite::ConnectionManagement.current_db != "default"
    provider = Discourse.current_user_provider.new(request.env)
    return false if @reject_api_keys && (provider.is_api? || provider.is_user_api?)
    current_user = CurrentUser.lookup_from_env(request.env)
    current_user&.admin? && custom_admin_check(request)
  rescue Discourse::InvalidAccess, Discourse::ReadOnly
    false
  end

  # Extensibility point: plugins can overwrite this to add additional checks
  # if they require.
  def custom_admin_check(request)
    true
  end
end
