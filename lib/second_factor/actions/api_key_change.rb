# frozen_string_literal: true

module SecondFactor::Actions
  class ApiKeyChange < Base
    def no_second_factors_enabled!(_params)
    end

    def second_factor_auth_completed!(intent)
      ensure_browser_session!
      intent
    end

    private

    def ensure_browser_session!
      env = request.env
      provider = Auth::DefaultCurrentUserProvider
      if !env[provider::USER_TOKEN_KEY] || env[provider::API_KEY_ENV] ||
           env[provider::USER_API_KEY_ENV] || guardian.shared_session_request? ||
           current_user.is_impersonating
        raise Discourse::InvalidAccess.new(
                nil,
                nil,
                custom_message:
                  "second_factor_auth.actions.#{self.class.name.demodulize.underscore}.browser_required",
              )
      end
    end
  end
end
