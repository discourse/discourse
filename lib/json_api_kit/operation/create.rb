# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Create < Resource
      def success_statuses = %w[201]

      def body = Request::Body

      private

      def allows_http_method?(http_method) = http_method.post?
    end
  end
end
