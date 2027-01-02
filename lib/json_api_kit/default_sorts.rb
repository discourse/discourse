# frozen_string_literal: true

module JsonApiKit
  class DefaultSorts
    def initialize(changes, removed_sorts: RemovedSorts.new(changes))
      @changes = changes
      @removed_sorts = removed_sorts
      @orderings = {}
    end

    def for(resource_class)
      orderings[resource_class] ||= History.new(
        resource: resource_class,
        changes:,
        removed_sorts:,
      ).ordering
    end

    private

    attr_reader :changes, :removed_sorts, :orderings
  end
end
