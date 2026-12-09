# frozen_string_literal: true

module SecondFactor::Actions
  class RestoreApiKey < ApiKeyChange
    def challenge_scope
      "api-key:#{@opts.fetch(:key_id)}"
    end

    def second_factor_auth_required!(_params)
      ensure_browser_session!
      {
        callback_params: @opts.fetch(:intent),
        redirect_url: @opts.fetch(:intent).fetch(:redirect_url),
        description:
          I18n.t(
            "second_factor_auth.actions.restore_api_key.description",
            key: @opts.fetch(:truncated_key),
          ),
      }
    end
  end
end
