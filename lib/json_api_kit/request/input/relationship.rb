# frozen_string_literal: true

module JsonApiKit
  class Request
    class Input
      class Relationship < Collection
        def self.contract_class = Contract::Relationship
      end
    end
  end
end
