# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Transition < Resource
      private

      def allows_http_method?(http_method) = http_method.post?
    end
  end
end
