# frozen_string_literal: true

module JsonApiKit
  class Edition
    class << self
      def for(version) = new(VersionChanges.core.after(version))

      def current = new([])
    end

    def initialize(changes)
      @changes = changes.dup.freeze
    end

    def glossary
      @glossary ||= Glossary.new([Glossary::CasingRule, Glossary::VersionRule.new(changes)])
    end

    def default_sorts = @default_sorts ||= DefaultSorts.new(changes, removed_sorts:)

    def sorts_for(resource) = resource.sorts.with(removed_sorts.for(resource.type))

    def filters_for(resource) = resource.filters.with(removed_filters.for(resource.type))

    def existing_values(resource:, id:)
      ExistingValues.for(changes, current: resource.current_values(id))
    end

    def converts?(name)
      changes
        .reverse_each
        .reduce(name) do |current, change|
          return true if change.converts?(current)
          change.previous_names(current).sole
        end
      false
    end

    private

    attr_reader :changes

    def removed_filters = @removed_filters ||= RemovedFilters.new(changes)

    def removed_sorts = @removed_sorts ||= RemovedSorts.new(changes)
  end
end
