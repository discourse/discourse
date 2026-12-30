# frozen_string_literal: true

require "json"

module Patreon
  class Tokens
    def self.update!
      adapter = ApiVersion.current

      response =
        FinalDestination::HTTP.post(
          URI.join(adapter.token_base_url, adapter.token_path),
          URI.encode_www_form(
            {
              grant_type: "refresh_token",
              refresh_token: SiteSetting.patreon_creator_refresh_token,
              client_id: SiteSetting.patreon_client_id,
              client_secret: SiteSetting.patreon_client_secret,
            },
          ),
          { "Content-Type" => "application/x-www-form-urlencoded" },
        )

      if response.code.to_i == 200
        tokens = JSON.parse(response.body)
        SiteSetting.patreon_creator_access_token = tokens["access_token"]
        SiteSetting.patreon_creator_refresh_token = tokens["refresh_token"]
      else
        Rails.logger.warn("Patreon token refresh failed with status: #{response.code.to_i}.")
      end
    end
  end
end
