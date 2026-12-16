# frozen_string_literal: true

module JsonApiKit
  class Request
    class Inputs
      class Update < Inputs
        private

        delegate :path_parameters, to: :request, private: true

        def id = path_parameters[:id]

        def parse_body = Body::Update.parse(raw_post, resource:, id:)
      end
    end
  end
end
