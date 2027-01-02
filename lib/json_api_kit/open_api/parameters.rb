# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Parameters
      def initialize(endpoint, components:, version:)
        @endpoint = endpoint
        @components = components
        @version = version
      end

      def to_a
        path_parameters + [api_version_parameter] + Query.new(operation, components:).to_a
      end

      private

      attr_reader :endpoint, :components, :version

      delegate :operation, to: :endpoint, private: true

      def path_parameters
        endpoint.path.parameters.uniq.map do |parameter|
          {
            "name" => parameter.to_s,
            "in" => "path",
            "required" => true,
            "schema" => {
              "type" => "string",
            },
          }
        end
      end

      def api_version_parameter
        components.parameter("ApiVersion", source: :api_version_parameter) do
          {
            "name" => "Api-Version",
            "in" => "header",
            "required" => true,
            "schema" => {
              "type" => "string",
              "format" => "date",
              "examples" => [version.to_s],
            },
          }
        end
      end
    end
  end
end
