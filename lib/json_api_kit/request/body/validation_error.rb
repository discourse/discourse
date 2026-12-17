# frozen_string_literal: true

module JsonApiKit
  class Request
    class Body
      class ValidationError < JsonApiKit::ValidationError
        delegate :source, to: :location

        def initialize(error, location:)
          @location = location.nearest_existing
          super(error)
        end

        def detail = error.message

        private

        attr_reader :location
      end
    end
  end
end
