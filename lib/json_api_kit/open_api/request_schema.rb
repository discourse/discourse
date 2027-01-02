# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class RequestSchema
      BUILDERS = {
        Request::Body::Empty => ->(_operation, _components) { nil },
        Request::Body => ->(operation, components) do
          ResourceRequest.create(operation.subject, components:)
        end,
        Request::Body::Update => ->(operation, components) do
          ResourceRequest.update(operation.subject, components:)
        end,
        Request::Body::Linkage => ->(operation, components) do
          Linkage.new(operation.relationship, components:)
        end,
      }.freeze
      private_constant :BUILDERS

      def initialize(operation, components:)
        @operation = operation
        @components = components
      end

      def ref
        return unless request

        components.schema_for(request.resource, request.role) do
          request_envelope(request.data_schema)
        end
      end

      private

      attr_reader :operation, :components

      def request = @request ||= build_request

      def build_request
        BUILDERS
          .fetch(operation.body) do
            raise ArgumentError, "unsupported request body #{operation.body}."
          end
          .call(operation, components)
      end

      def request_envelope(data_schema)
        {
          "type" => "object",
          "required" => ["data"],
          "properties" => {
            "data" => data_schema,
            "errors" => false,
          },
        }
      end
    end
  end
end
