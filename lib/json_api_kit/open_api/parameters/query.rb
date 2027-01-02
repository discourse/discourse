# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Parameters
      class Query
        FAMILIES = {
          "fields" => :field_parameters,
          "include" => :include_parameters,
          "sort" => :sort_parameters,
          "filter" => :filter_parameters,
          "page" => :page_parameters,
        }.freeze
        private_constant :FAMILIES

        def initialize(operation, components:)
          @operation = operation
          @components = components
        end

        def to_a
          families.flat_map { send(FAMILIES.fetch(it)) }.sort_by { it.fetch("name") }
        end

        private

        attr_reader :operation, :components

        delegate :edition, :surface_for, to: :components, private: true
        delegate :glossary, to: :edition, private: true

        def contract_class = operation.query_input.contract_class

        def families = contract_class.attribute_names

        def surface = @surface ||= surface_for(operation.subject)

        def includable? = families.include?("include")

        def field_parameters
          fieldset_types.map { |wire_type| QueryParameter.csv("fields[#{wire_type}]") }
        end

        def fieldset_types
          [surface.type, *targets.map { surface_for(it).type }].uniq.sort
        end

        def targets = includable? ? surface.included_resources : []

        def include_parameters
          return [] if surface.include_paths.empty?

          [QueryParameter.csv("include", enum: surface.include_paths.sort)]
        end

        def sort_parameters
          return [] if surface.sorts.empty?

          [QueryParameter.csv("sort", enum: terms)]
        end

        def terms = surface.sorts.sort.flat_map { [it, "-#{it}"] }

        def filter_parameters
          filter_names.flat_map do |name|
            [
              QueryParameter.scalar("filter[#{name}]", "type" => "string"),
              QueryParameter.repeated("filter[#{name}][]", min_items: 1),
            ]
          end
        end

        def filter_names = (local_filter_names + nested_filter_names).uniq.sort

        def local_filter_names = contract_class.local_filters? ? surface.filters : []

        def nested_filter_names
          return [] unless includable?

          surface.include_targets.flat_map do |path, target|
            next [] unless FilterPaths.traversable?(path)
            surface_for(target).filters.map { "#{path}.#{it}" }
          end
        end

        def page_parameters
          Page.new(surface, glossary:).to_a
        end
      end
    end
  end
end
