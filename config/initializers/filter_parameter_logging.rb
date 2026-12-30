# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Configure sensitive parameters which will be filtered from the log file.
Rails.application.config.filter_parameters += %i[
  password
  payload_url
  token
  verification_code
  login_code
  api_key
  second_factor_token
  secret
  top_url
  entry_url
  referrer
  ip
]

# Site settings marked with `secret: true` in their definition must never be
# written to request logs, so derive the list instead of hardcoding each name.
Rails.application.config.to_prepare do
  Rails.application.config.filter_parameters |= SiteSetting.secret_settings.to_a
end
