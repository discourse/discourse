# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class << self
      def json_api_content(schema_ref)
        { MediaType::JSON_API => { "schema" => schema_ref } }
      end

      def closed_object(properties, required: nil)
        {
          "type" => "object",
          "additionalProperties" => false,
          "required" => required,
          "properties" => properties,
        }.compact
      end
    end
  end
end
