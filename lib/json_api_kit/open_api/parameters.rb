# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Parameters
      FAMILIES = {
        "fields" => :field_parameters,
        "include" => :include_parameters,
        "sort" => :sort_parameters,
        "filter" => :filter_parameters,
        "page" => :page_parameters,
      }.freeze
      private_constant :FAMILIES

      def initialize(endpoint, components:, version:)
        @endpoint = endpoint
        @components = components
        @version = version
      end

      def to_a
        path_parameters + [api_version_parameter] + query_parameters.sort_by { it.fetch("name") }
      end

      private

      attr_reader :endpoint, :components, :version

      delegate :operation, to: :endpoint, private: true
      delegate :edition, to: :components, private: true
      delegate :glossary, to: :edition, private: true

      def surface = @surface ||= components.surface_for(operation.subject)

      def contract_class = operation.query_input.contract_class

      def path_parameters
        endpoint.path.parameters.uniq.map do |parameter|
          {
            "name" => parameter.to_s,
            "in" => "path",
            "required" => true,
            "schema" => {
              "type" => "string",
            },
          }
        end
      end

      def api_version_parameter
        components.parameter("ApiVersion", source: :api_version_parameter) do
          {
            "name" => "Api-Version",
            "in" => "header",
            "required" => true,
            "schema" => {
              "type" => "string",
              "format" => "date",
              "examples" => [version.to_s],
            },
          }
        end
      end

      def query_parameters
        contract_class.attribute_names.flat_map { send(FAMILIES.fetch(it)) }
      end

      def field_parameters
        fieldset_types.map do |wire_type|
          csv_query_parameter("fields[#{wire_type}]", items: { "type" => "string" })
        end
      end

      def fieldset_types
        targets = includable? ? surface.included_resources : []
        [surface.type, *targets.map { components.surface_for(it).type }].uniq.sort
      end

      def include_parameters
        return [] if surface.include_paths.empty?

        [
          csv_query_parameter(
            "include",
            items: {
              "type" => "string",
              "enum" => surface.include_paths.sort,
            },
          ),
        ]
      end

      def sort_parameters
        return [] if surface.sorts.empty?

        terms = surface.sorts.sort.flat_map { [it, "-#{it}"] }
        [csv_query_parameter("sort", items: { "type" => "string", "enum" => terms })]
      end

      def filter_parameters
        filter_names.flat_map do |name|
          [
            query_parameter("filter[#{name}]", "type" => "string"),
            exploded_array_query_parameter("filter[#{name}][]", min_items: 1),
          ]
        end
      end

      def filter_names = (local_filter_names + nested_filter_names).uniq.sort

      def local_filter_names = contract_class.local_filters? ? surface.filters : []

      def nested_filter_names
        return [] unless includable?

        surface.include_targets.flat_map do |path, target|
          next [] unless FilterPaths.traversable?(path)
          components.surface_for(target).filters.map { "#{path}.#{it}" }
        end
      end

      def page_parameters
        [
          query_parameter(
            page_name("size"),
            "type" => "integer",
            "minimum" => 1,
            "maximum" => surface.page_limits.max,
            "default" => surface.page_limits.size,
          ),
          query_parameter(page_name("after"), "type" => "string"),
          query_parameter(page_name("before"), "type" => "string"),
          query_parameter(page_name("item_cursors"), "type" => "boolean"),
          *anchor_window_parameters,
        ]
      end

      def anchor_window_parameters
        return [] if surface.anchors.empty?

        anchor_key = glossary.unscoped_member(declared: "anchor")
        [
          query_parameter(page_name("before_size"), "type" => "integer", "minimum" => 0),
          query_parameter(page_name("after_size"), "type" => "integer", "minimum" => 0),
          query_parameter(page_name("include_anchor"), "type" => "boolean"),
          *surface.anchors.sort.map do |anchor|
            query_parameter("page[#{anchor_key}][#{anchor}]", "type" => "string")
          end,
        ]
      end

      def page_name(declared) = "page[#{glossary.unscoped_member(declared:)}]"

      def includable? = contract_class.attribute_names.include?("include")

      def csv_query_parameter(name, items:)
        {
          "name" => name,
          "in" => "query",
          "style" => "form",
          "explode" => false,
          "schema" => {
            "type" => "array",
            "items" => items,
          },
        }
      end

      def exploded_array_query_parameter(name, min_items:)
        {
          "name" => name,
          "in" => "query",
          "style" => "form",
          "explode" => true,
          "schema" => {
            "type" => "array",
            "items" => {
              "type" => "string",
            },
            "minItems" => min_items,
          },
        }
      end

      def query_parameter(name, schema)
        { "name" => name, "in" => "query", "schema" => schema }
      end
    end
  end
end
