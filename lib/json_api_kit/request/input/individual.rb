# frozen_string_literal: true

module JsonApiKit
  class Request
    class Input
      class Individual < Input
        def self.contract_class = Contract::Individual
      end
    end
  end
end
