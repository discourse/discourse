# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class ErrorDocumentSchema
      def initialize(components:)
        @components = components
      end

      def ref
        components.schema("ErrorDocument", source: :error_document) do
          OpenApi.closed_object(
            { "errors" => { "type" => "array", "minItems" => 1, "items" => error_ref } },
            required: ["errors"],
          )
        end
      end

      private

      attr_reader :components

      def error_ref
        components.schema("Error", source: :error_object) do
          OpenApi.closed_object(error_properties, required: %w[status title])
        end
      end

      def error_properties
        {
          "status" => {
            "type" => "string",
          },
          "title" => {
            "type" => "string",
          },
          "detail" => {
            "type" => "string",
          },
          "source" => source_schema,
          "links" => links_schema,
          "meta" => {
            "type" => "object",
          },
        }
      end

      def source_schema
        OpenApi.closed_object(
          {
            "pointer" => {
              "type" => "string",
            },
            "parameter" => {
              "type" => "string",
            },
            "header" => {
              "type" => "string",
            },
          },
        )
      end

      def links_schema
        OpenApi.closed_object({ "type" => { "type" => "string" } }, required: ["type"])
      end
    end
  end
end
