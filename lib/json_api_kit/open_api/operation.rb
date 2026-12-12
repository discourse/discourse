# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Operation
      SUCCESS_RESPONSES = {
        "200" => :ok_response,
        "201" => :created_response,
        "204" => :no_content_response,
      }.freeze
      ERROR_STATUSES = %w[400 401 403 404 406 409 415 422 429 500].freeze
      private_constant :SUCCESS_RESPONSES, :ERROR_STATUSES

      def initialize(endpoint, components:, version:)
        @endpoint = endpoint
        @components = components
        @version = version
      end

      def to_h
        {
          "parameters" => Parameters.new(endpoint, components:, version:).to_a,
          "requestBody" => request_body,
          "responses" => responses,
        }.compact
      end

      private

      attr_reader :endpoint, :components, :version

      delegate :operation, to: :endpoint, private: true

      def request_body
        ref = RequestSchema.new(operation, components:).ref
        return unless ref

        { "required" => true, "content" => json_api_content(ref) }
      end

      def responses = success_responses.merge(error_responses)

      def success_responses
        operation.success_statuses.to_h { [it, send(SUCCESS_RESPONSES.fetch(it))] }
      end

      def ok_response = document_response("OK")

      def created_response
        extra_headers =
          if components.surface_for(operation.subject).addressable?
            { "Location" => location_header }
          else
            {}
          end
        document_response("Created", extra_headers:)
      end

      def document_response(description, extra_headers: {})
        {
          "description" => description,
          "headers" => { "Api-Version" => api_version_header }.merge(extra_headers),
          "content" =>
            json_api_content(
              DocumentSchema.new(operation.document, operation.subject, components:).ref,
            ),
        }
      end

      def no_content_response
        { "description" => "No Content", "headers" => { "Api-Version" => api_version_header } }
      end

      def error_responses
        error_ref =
          components.response("Error", source: :error_response) do
            {
              "description" => "JSON:API error response",
              "content" => json_api_content(ErrorDocumentSchema.new(components:).ref),
            }
          end
        ERROR_STATUSES.to_h { [it, error_ref] }
      end

      def json_api_content(schema_ref)
        { MediaType::JSON_API => { "schema" => schema_ref } }
      end

      def api_version_header
        components.header("ApiVersion", source: :api_version_header) do
          { "schema" => { "type" => "string", "format" => "date" } }
        end
      end

      def location_header
        components.header("Location", source: :location_header) do
          { "schema" => { "type" => "string" } }
        end
      end
    end
  end
end
