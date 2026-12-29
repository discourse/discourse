# frozen_string_literal: true

module DiscourseAi
  module Inference
    class CloudflareWorkersAi
      def initialize(endpoint, api_token, referer = Discourse.base_url)
        @endpoint = endpoint
        @api_token = api_token
        @referer = referer
      end

      attr_reader :endpoint, :api_token, :referer

      def perform!(content, task: nil)
        headers = {
          "Referer" => Discourse.base_url,
          "Content-Type" => "application/json",
          "Authorization" => "Bearer #{api_token}",
        }

        payload = { text: [content] }

        response =
          FinalDestination::HTTP.post(
            URI(endpoint),
            JSON.generate(payload),
            headers.merge({ "Content-Type" => "application/json" }),
          )

        if response.code.to_i == 200
          JSON.parse(response.body, symbolize_names: true).dig(:result, :data).first
        else
          raise EmbeddingInferenceError.from_response(
                  provider: EmbeddingDefinition::CLOUDFLARE,
                  response: response,
                )
        end
      end
    end
  end
end
