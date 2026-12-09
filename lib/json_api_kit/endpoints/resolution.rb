# frozen_string_literal: true

module JsonApiKit
  module Endpoints
    class Resolution
      def initialize(controller:, path:, http_method:, action_name:, defaults: {})
        @controller = controller
        @path = path
        @http_method = HttpMethod.for(http_method)
        @action_name = action_name.to_s
        @defaults = defaults
      end

      def endpoints
        verify_controller!
        resolve
      end

      private

      attr_reader :controller, :path, :http_method, :action_name, :defaults

      delegate :declared_resource, :action_methods, :operation_for, to: :controller, private: true

      def verify_controller!
        unless declared_resource
          raise EndpointController::UnsupportedRoute, "controller declares no resource."
        end
        if action_methods.exclude?(action_name)
          raise EndpointController::UnsupportedRoute,
                "action #{action_name.inspect} is not defined."
        end
      end

      def resolve
        unless operation.compatible_with?(http_method)
          raise EndpointController::UnsupportedRoute,
                "#{operation.class} does not allow #{http_method}."
        end

        [endpoint(operation)]
      end

      def endpoint(operation, path: self.path)
        Endpoint.new(path:, http_method:, controller:, action_name:, operation:)
      end

      def operation = @operation ||= operation_for(action_name, http_method:)
    end
  end
end
