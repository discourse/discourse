# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Delete < Resource
      def document = nil

      def query_input = Request::Input::Empty

      def success_statuses = %w[204]

      private

      def allows_http_method?(http_method) = http_method.delete?
    end
  end
end
