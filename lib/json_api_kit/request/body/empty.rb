# frozen_string_literal: true

module JsonApiKit
  class Request
    class Body
      class Empty
        def invalid? = false

        def parameters = {}

        def validation_errors(errors)
          errors.map { JsonApiKit::ValidationError.new(it) }
        end
      end
    end
  end
end
