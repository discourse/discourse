# frozen_string_literal: true

module Discourse
  module RouteRecognitionLimits
    MAX_PATH_BYTES = 10_500
    MAX_PATH_SEPARATORS = 64

    def self.path_exceeds_limits?(path)
      str = path.to_s
      str.bytesize > MAX_PATH_BYTES || str.count("/.") > MAX_PATH_SEPARATORS
    end

    module RouteSetExtension
      def recognize_path(path, environment = {})
        if Discourse::RouteRecognitionLimits.path_exceeds_limits?(path)
          raise ActionController::RoutingError, "No route matches #{path.inspect}"
        end

        super
      end

      def recognize_path_with_request(req, path, extras, raise_on_missing: true)
        if Discourse::RouteRecognitionLimits.path_exceeds_limits?(path)
          return nil unless raise_on_missing
          raise ActionController::RoutingError, "No route matches #{path.inspect}"
        end

        super
      end
    end
  end
end
