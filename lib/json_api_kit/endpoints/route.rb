# frozen_string_literal: true

module JsonApiKit
  module Endpoints
    class Route
      def initialize(route)
        @route = route
      end

      def kit? = controller.is_a?(Class) && controller < EndpointController

      def endpoints
        http_methods.flat_map do |http_method|
          controller.endpoints_for(path:, http_method:, action_name:, defaults:)
        end
      rescue Endpoint::Path::Unsupported,
             HttpMethod::Unsupported,
             EndpointController::UnsupportedRoute => error
        raise UndocumentableRoute, "#{route_label}: #{error.message}"
      end

      private

      attr_reader :route

      delegate :defaults, to: :route, private: true

      def controller
        @controller ||=
          defaults[:controller].presence.try { "#{it}_controller".camelize.safe_constantize }
      end

      def action_name = defaults[:action].to_s

      def path = @path ||= Endpoint::Path.from_pattern(route.path)

      def http_methods = @http_methods ||= HttpMethod.from_verb(route.verb)

      def route_label = "#{route.verb} #{route.path.spec} (#{controller}##{action_name})"
    end
  end
end
