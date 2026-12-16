# frozen_string_literal: true

module DiscourseAi
  module Inference
    class HuggingFaceTextEmbeddings
      def initialize(endpoint, key, referer = Discourse.base_url)
        @endpoint = endpoint
        @key = key
        @referer = referer
      end

      attr_reader :endpoint, :key, :referer

      class << self
        def reranker_configured?
          SiteSetting.ai_hugging_face_tei_reranker_endpoint.present? ||
            SiteSetting.ai_hugging_face_tei_reranker_endpoint_srv.present?
        end

        def rerank(content, candidates)
          headers = { "Referer" => Discourse.base_url, "Content-Type" => "application/json" }
          body = { query: content, texts: candidates, truncate: true }.to_json

          if SiteSetting.ai_hugging_face_tei_reranker_endpoint_srv.present?
            service =
              DiscourseAi::Utils::DnsSrv.lookup(
                SiteSetting.ai_hugging_face_tei_reranker_endpoint_srv,
              )
            api_endpoint = "https://#{service.target}:#{service.port}"
          else
            api_endpoint = SiteSetting.ai_hugging_face_tei_reranker_endpoint
          end

          if SiteSetting.ai_hugging_face_tei_reranker_api_key.present?
            headers["X-API-KEY"] = SiteSetting.ai_hugging_face_tei_reranker_api_key
            headers["Authorization"] = "Bearer #{SiteSetting.ai_hugging_face_tei_reranker_api_key}"
          end

          uri = URI("#{api_endpoint}/rerank")
          response =
            FinalDestination::HTTP.start(
              uri.hostname,
              uri.port,
              use_ssl: uri.is_a?(URI::HTTPS),
              allow_custom_ports: true,
            ) { |http| http.post(uri.request_uri, body, headers) }

          raise Net::HTTPBadResponse.new("HTTP #{response.code}") if response.code.to_i != 200

          JSON.parse(response.body, symbolize_names: true)
        end
      end

      def classify_by_sentiment!(content)
        response = do_request!(content)

        JSON.parse(response.body, symbolize_names: true)
      end

      def perform!(content, task: nil)
        response = request(content)
        if response.code.to_i != 200
          raise EmbeddingInferenceError.from_response(
                  provider: EmbeddingDefinition::HUGGING_FACE,
                  response: response,
                )
        end

        JSON.parse(response.body, symbolize_names: true).first
      end

      private

      def do_request!(content)
        response = request(content)
        raise Net::HTTPBadResponse.new("HTTP #{response.code}") if response.code.to_i != 200

        response
      end

      def request(content)
        headers = { "Referer" => referer, "Content-Type" => "application/json" }
        body = { inputs: content, truncate: true }.to_json

        if key.present?
          headers["X-API-KEY"] = key
          headers["Authorization"] = "Bearer #{key}"
        end

        uri = URI(endpoint)
        FinalDestination::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl: uri.is_a?(URI::HTTPS),
          allow_custom_ports: true,
        ) { |http| http.post(uri.request_uri, body, headers) }
      end
    end
  end
end
