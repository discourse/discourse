# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Individual < Resource
      # Uses Request::Body rather than Body::Empty so read actions keep existing
      # behavior if a controller accesses request_body directly.
      def inputs(request, resource:) = Request::Inputs.new(request, resource:)
    end
  end
end
