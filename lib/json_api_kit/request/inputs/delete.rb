# frozen_string_literal: true

module JsonApiKit
  class Request
    class Inputs
      class Delete < Inputs
        private

        def parse_query = Input::Empty.new(query_parameters, resource:, edition: resource.edition)

        def parse_body = Body::Empty.new
      end
    end
  end
end
