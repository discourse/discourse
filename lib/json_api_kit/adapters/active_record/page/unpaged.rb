# frozen_string_literal: true

module JsonApiKit
  module Adapters
    class ActiveRecord < Adapter
      module Page
        class Unpaged
          def paginate(scope, **) = Pagination::Unpaged.new(scope)
        end
      end
    end
  end
end
