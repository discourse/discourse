# frozen_string_literal: true

module JsonApiKit
  class Resource
    module Sorting
      extend ActiveSupport::Concern

      UndeclaredDefault = Class.new(StandardError)

      included do
        class_attribute :declared_unique_by, instance_accessor: false, instance_predicate: false
        class_attribute :declared_sorts,
                        default: [].freeze,
                        instance_accessor: false,
                        instance_predicate: false
        class_attribute :declared_default_sort,
                        default: {}.freeze,
                        instance_accessor: false,
                        instance_predicate: false
        private_class_method :declared_sorts,
                             :declared_sorts=,
                             :declared_default_sort,
                             :declared_default_sort=,
                             :declared_unique_by,
                             :declared_unique_by=
      end

      class_methods do
        delegate :order, to: :adapter_definition

        def sort(name, **options)
          self.declared_sorts = declared_sorts + [Declarations::Sort.new(name, **options)]
        end

        def default_sort(ordering)
          self.declared_default_sort = default_ordering(ordering)
        end

        def default_ordering(ordering = declared_default_sort) = resolve_ordering(ordering)

        def resolve_ordering(ordering, sort_names: self.sort_names)
          verify_sorts(ordering.keys, sort_names:)
          ordering.each_value { Declarations::Sort.verify_direction!(it) }
          ordering.transform_keys(&:to_s).freeze
        end

        def unique_by(*columns)
          self.declared_unique_by = columns
        end

        def unique_key = declared_unique_by

        def sort_names = declared_sorts.map(&:name)

        def sorts
          Declarations::Sorts.new(declared_sorts)
        end

        private

        def verify_sorts(names, sort_names:)
          missing = names.map(&:to_s) - sort_names
          raise UndeclaredDefault, no_such_sort(missing) unless missing.empty?
        end

        def no_such_sort(names)
          "#{self}: default sort uses undeclared sorts: #{names.join(", ")}. " \
            "Add the missing `sort` declarations."
        end
      end

      delegate :unique_key, to: :class
      delegate :order, to: :adapter
      delegate :names, to: :sorts, prefix: :sort

      def sorts = @sorts ||= edition.sorts_for(self.class)

      def sortable_by?(ordering:) = (ordering.keys - sort_names).empty?
    end
  end
end
