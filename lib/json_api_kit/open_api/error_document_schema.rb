# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class ErrorDocumentSchema
      def initialize(components:)
        @components = components
      end

      def ref
        components.schema("ErrorDocument", source: :error_document) do
          {
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["errors"],
            "properties" => {
              "errors" => {
                "type" => "array",
                "minItems" => 1,
                "items" => error_ref,
              },
            },
          }
        end
      end

      private

      attr_reader :components

      def error_ref
        components.schema("Error", source: :error_object) do
          {
            "type" => "object",
            "additionalProperties" => false,
            "required" => %w[status title],
            "properties" => {
              "status" => {
                "type" => "string",
              },
              "title" => {
                "type" => "string",
              },
              "detail" => {
                "type" => "string",
              },
              "source" => {
                "type" => "object",
                "additionalProperties" => false,
                "properties" => {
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
              },
              "links" => {
                "type" => "object",
                "additionalProperties" => false,
                "required" => ["type"],
                "properties" => {
                  "type" => {
                    "type" => "string",
                  },
                },
              },
              "meta" => {
                "type" => "object",
              },
            },
          }
        end
      end
    end
  end
end
