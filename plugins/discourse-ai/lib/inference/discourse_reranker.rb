# frozen_string_literal: true

module DiscourseAi
  module Inference
    class DiscourseReranker
      def self.perform!(endpoint, model, content, candidates, api_key)
        headers = { "Referer" => Discourse.base_url, "Content-Type" => "application/json" }

        headers["X-API-KEY"] = api_key if api_key.present?

        response =
          FinalDestination::HTTP.post(
            URI(endpoint),
            JSON.generate({ model: model, content: content, candidates: candidates }),
            headers.merge({ "Content-Type" => "application/json" }),
          )

        raise Net::HTTPBadResponse unless response.code.to_i == 200

        JSON.parse(response.body, symbolize_names: true)
      end
    end
  end
end
