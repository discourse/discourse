# frozen_string_literal: true

module DiscourseAi
  module Inference
    class DiscourseReranker
      def self.perform!(endpoint, model, content, candidates, api_key)
        headers = { "Referer" => Discourse.base_url, "Content-Type" => "application/json" }

        headers["X-API-KEY"] = api_key if api_key.present?

        uri = URI(endpoint)
        response =
          FinalDestination::HTTP.start(
            uri.hostname,
            uri.port,
            use_ssl: uri.is_a?(URI::HTTPS),
            allow_custom_ports: true,
          ) do |http|
            http.post(
              uri.request_uri,
              JSON.generate({ model: model, content: content, candidates: candidates }),
              headers.merge({ "Content-Type" => "application/json" }),
            )
          end

        raise Net::HTTPBadResponse unless response.code.to_i == 200

        JSON.parse(response.body, symbolize_names: true)
      end
    end
  end
end
