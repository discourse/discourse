# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Update < Resource
      def body = Request::Body::Update

      private

      def allows_http_method?(http_method) = http_method.patch?
    end
  end
end
