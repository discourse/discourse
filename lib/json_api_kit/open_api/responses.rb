# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Responses
      SUCCESS_RESPONSES = {
        "200" => :ok_response,
        "201" => :created_response,
        "204" => :no_content_response,
      }.freeze
      ERROR_STATUSES = %w[400 401 403 404 406 409 415 422 429 500].freeze
      private_constant :SUCCESS_RESPONSES, :ERROR_STATUSES

      def initialize(operation, components:)
        @operation = operation
        @components = components
      end

      def to_h = success_responses.merge(error_responses)

      private

      attr_reader :operation, :components

      def success_responses
        operation.success_statuses.to_h { [it, send(SUCCESS_RESPONSES.fetch(it))] }
      end

      def ok_response = document_response("OK")

      def created_response = document_response("Created", extra_headers: created_headers)

      def created_headers
        return {} unless components.surface_for(operation.subject).addressable?

        { "Location" => location_header }
      end

      def document_response(description, extra_headers: {})
        {
          "description" => description,
          "headers" => { "Api-Version" => api_version_header }.merge(extra_headers),
          "content" => OpenApi.json_api_content(document_schema_ref),
        }
      end

      def document_schema_ref
        DocumentSchema.new(operation.document, operation.subject, components:).ref
      end

      def no_content_response
        { "description" => "No Content", "headers" => { "Api-Version" => api_version_header } }
      end

      def error_responses
        ERROR_STATUSES.to_h { [it, it == "429" ? too_many_requests_response : error_response] }
      end

      def error_response
        components.response("Error", source: :error_response) do
          { "description" => "JSON:API error response", "content" => error_content }
        end
      end

      def too_many_requests_response
        components.response("TooManyRequests", source: :too_many_requests_response) do
          {
            "description" => "JSON:API rate limit error response",
            "headers" => {
              "Retry-After" => retry_after_header,
              "Discourse-Rate-Limit-Error-Code" => rate_limit_error_code_header,
            },
            "content" => error_content,
          }
        end
      end

      def error_content = OpenApi.json_api_content(ErrorDocumentSchema.new(components:).ref)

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

      def retry_after_header
        components.header("RetryAfter", source: :retry_after_header) do
          { "schema" => { "type" => "integer", "minimum" => 0 } }
        end
      end

      def rate_limit_error_code_header
        components.header("RateLimitErrorCode", source: :rate_limit_error_code_header) do
          { "schema" => { "type" => "string" } }
        end
      end
    end
  end
end
