# frozen_string_literal: true

module JsonApiKit
  class Request
    class Contract
      class Individual < Contract
        include Fields
        include Including
        include Filtering

        def self.local_filters? = false
      end
    end
  end
end
