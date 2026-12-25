# frozen_string_literal: true

module JsonApiKit
  class Operation
    class LinkageWrite < Relationship
      def document = relationship.linkage_document

      def query_input = Request::Input::Empty

      def success_statuses = %w[200 204]

      def body = Request::Body::Linkage

      private

      def allows_http_method?(http_method) = relationship.writable_with?(http_method)
    end
  end
end
