# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class ResourceSchema
      def initialize(resource, components:)
        @resource = resource
        @components = components
      end

      def resource_ref
        components.schema_for(resource, "Resource") do
          OpenApi.closed_object(resource_properties, required: resource_required)
        end
      end

      def identifier_ref
        components.schema_for(resource, "Identifier") do
          OpenApi.closed_object(
            { **identity_properties, "meta" => page_meta_ref },
            required: %w[type id],
          )
        end
      end

      private

      attr_reader :resource, :components

      def surface = @surface ||= components.surface_for(resource)

      def resource_required = ["type", "id", ("links" if surface.addressable?)].compact

      def resource_properties
        {
          **identity_properties,
          "attributes" => attributes_schema,
          "relationships" => relationships_schema,
          "links" => resource_links_schema,
          "meta" => page_meta_ref,
        }.compact
      end

      def identity_properties
        {
          "type" => {
            "type" => "string",
            "const" => surface.type,
          },
          "id" => {
            "type" => "string",
          },
        }
      end

      def attributes_schema
        fields_schema(surface.attributes) { TypeSchema.for_attribute(resource, it) }
      end

      def relationships_schema
        fields_schema(surface.relationships) do |declaration|
          Relationship.new(declaration, surface:, components:).to_h
        end
      end

      def fields_schema(fields)
        return if fields.empty?

        OpenApi.closed_object(fields.sort_by(&:name).to_h { [it.name, yield(it.declaration)] })
      end

      def resource_links_schema
        return unless surface.addressable?

        OpenApi.closed_object({ "self" => { "type" => "string" } }, required: ["self"])
      end

      def page_meta_ref
        components.schema("PageMeta", source: :page_meta) do
          OpenApi.closed_object({ "page" => page_schema }, required: ["page"])
        end
      end

      def page_schema
        OpenApi.closed_object({ "cursor" => { "type" => "string" } }, required: ["cursor"])
      end
    end
  end
end
