# frozen_string_literal: true

module JsonApiKit
  module Adapters
    class ActiveRecord < Adapter
      module Pagination
        class Unpaged
          def initialize(scope)
            @scope = scope
          end

          def rows = @rows ||= scope.map { Row.new(record: it, segment: nil) }

          def next = nil

          def previous = nil

          private

          attr_reader :scope
        end
      end
    end
  end
end
