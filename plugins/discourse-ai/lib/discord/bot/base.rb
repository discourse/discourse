# frozen_string_literal: true

module DiscourseAi
  module Discord::Bot
    class Base
      def initialize(body)
        @interaction = JSON.parse(body, object_class: OpenStruct)
        @query = @interaction.data.options.first.value
        @token = @interaction.token
      end

      def handle_interaction!
        raise NotImplementedError
      end

      def create_reply(reply)
        api_endpoint = "https://discord.com/api/webhooks/#{SiteSetting.ai_discord_app_id}/#{@token}"
        response =
          FinalDestination::HTTP.post(
            URI(api_endpoint),
            JSON.generate({ content: reply }),
            { "Content-Type" => "application/json" },
          )
        @reply_response = JSON.parse(response.body, symbolize_names: true)
      end

      def update_reply(reply)
        api_endpoint =
          "https://discord.com/api/webhooks/#{SiteSetting.ai_discord_app_id}/#{@token}/messages/@original"
        uri = URI(api_endpoint)
        response =
          FinalDestination::HTTP.start(
            uri.hostname,
            uri.port,
            use_ssl: uri.is_a?(URI::HTTPS),
          ) do |http|
            http.patch(
              uri.request_uri,
              JSON.generate({ content: reply }),
              { "Content-Type" => "application/json" },
            )
          end
        @last_update_response = JSON.parse(response.body, symbolize_names: true)
      end
    end
  end
end
