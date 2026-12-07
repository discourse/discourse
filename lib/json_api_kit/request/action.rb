# frozen_string_literal: true

module JsonApiKit
  class Request
    class Action < Data.define(:request, :resource, :kind)
      HTTP_KINDS = {
        "GET" => :read,
        "POST" => :create,
        "PATCH" => :update,
        "DELETE" => :delete,
      }.freeze

      def initialize(request:, resource:, kind: nil)
        super(request:, resource:, kind: kind || HTTP_KINDS.fetch(request.request_method, :read))
      end
    end
  end
end
