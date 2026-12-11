# frozen_string_literal: true

module SecondFactor::Actions
  class CreateApiKey < ApiKeyChange
    def self.privileged_target?(user)
      user.nil? || user.admin?
    end

    def challenge_scope
      request.path
    end

    def second_factor_auth_required!(_params)
      ensure_browser_session!
      username = @opts[:username]
      target =
        if username
          I18n.t("second_factor_auth.actions.create_api_key.single_user", username:)
        else
          I18n.t("second_factor_auth.actions.create_api_key.all_users")
        end
      {
        callback_params: @opts.fetch(:intent, {}),
        redirect_url: @opts.fetch(:redirect_url),
        description: "#{target} #{expiry_description}",
      }
    end

    private

    def expiry_description
      if expires_at = @opts[:expires_at]
        I18n.t(
          "second_factor_auth.actions.create_api_key.expires",
          date: I18n.l(expires_at.utc, format: :utc_deadline),
        )
      else
        I18n.t("second_factor_auth.actions.create_api_key.never_expires")
      end
    end
  end
end
