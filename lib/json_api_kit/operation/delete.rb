# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Delete < Resource
      def query_input = Request::Input::Empty

      private

      def allows_http_method?(http_method) = http_method.delete?
    end
  end
end
