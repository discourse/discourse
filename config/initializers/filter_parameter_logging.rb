# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Configure sensitive parameters which will be filtered from the log file.
Rails.application.config.filter_parameters += %i[
  password
  payload_url
  token
  verification_code
  login_code
  pop3_polling_password
  api_key
  apple_pem
  chat_integration_groupme_bot_ids
  s3_secret_access_key
  twitter_consumer_secret
  facebook_app_secret
  github_client_secret
  second_factor_token
  secret
  top_url
  entry_url
  referrer
  ip
]
