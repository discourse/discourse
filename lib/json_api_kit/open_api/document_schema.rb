# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class DocumentSchema
      def initialize(document_class, resource, components:)
        @shape = Shape.for(document_class)
        @resource = resource
        @components = components
      end

      def ref
        components.schema_for(resource, shape.role) { envelope }
      end

      private

      attr_reader :shape, :resource, :components

      def surface = @surface ||= components.surface_for(resource)

      def envelope = OpenApi.closed_object(properties, required: properties.keys)

      def properties
        @properties ||= {
          "data" => data_schema,
          "included" => included_schema,
          "links" => document_links_schema,
        }.compact
      end

      def data_schema = shape.data_schema(ResourceSchema.new(resource, components:))

      def included_schema
        return { "type" => "array", "maxItems" => 0 } if targets.empty?

        { "type" => "array", "items" => discriminated_items }
      end

      def targets = @targets ||= shape.included_resources(surface)

      def discriminated_items
        {
          "oneOf" => mapping.values.map { { "$ref" => it } },
          "discriminator" => {
            "propertyName" => "type",
            "mapping" => mapping,
          },
        }
      end

      def mapping
        @mapping ||=
          targets
            .sort_by { components.surface_for(it).type }
            .to_h do |target|
              [
                components.surface_for(target).type,
                ResourceSchema.new(target, components:).resource_ref.fetch("$ref"),
              ]
            end
      end

      def document_links_schema
        return unless shape.links?(surface)

        OpenApi.closed_object(shape.link_properties(document_self_link_ref), required: ["self"])
      end

      def document_self_link_ref
        components.schema("DocumentSelfLink", source: :document_self_link) do
          OpenApi.closed_object(
            { "href" => { "type" => "string" }, "type" => { "type" => "string" } },
            required: %w[href type],
          )
        end
      end
    end
  end
end
