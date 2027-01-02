# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Operation
      def initialize(endpoint, components:, version:)
        @endpoint = endpoint
        @components = components
        @version = version
      end

      def path_shape = path.template { "{}" }

      def path_template = path.template { "{#{it}}" }

      def method_key = http_method.to_s.downcase

      def source = "#{http_method} #{path} (#{controller}##{action_name})"

      def to_h
        {
          "parameters" => Parameters.new(endpoint, components:, version:).to_a,
          "requestBody" => request_body,
          "responses" => Responses.new(operation, components:).to_h,
        }.compact
      end

      private

      attr_reader :endpoint, :components, :version

      delegate :action_name,
               :controller,
               :http_method,
               :operation,
               :path,
               to: :endpoint,
               private: true

      def request_body
        return unless request_schema_ref

        { "required" => true, "content" => OpenApi.json_api_content(request_schema_ref) }
      end

      def request_schema_ref
        @request_schema_ref ||= RequestSchema.new(operation, components:).ref
      end
    end
  end
end
