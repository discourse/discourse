# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Resource < Operation
      def query_input = Request::Input::Individual

      def inputs(request, resource:)
        Request::Inputs.new(request, resource:, query_input:, body:)
      end
    end
  end
end
