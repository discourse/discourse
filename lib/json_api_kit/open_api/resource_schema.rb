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
          required = %w[type id]
          required << "links" if surface.addressable?
          {
            "type" => "object",
            "additionalProperties" => false,
            "required" => required,
            "properties" => resource_properties,
          }
        end
      end

      def identifier_ref
        components.schema_for(resource, "Identifier") do
          {
            "type" => "object",
            "additionalProperties" => false,
            "required" => %w[type id],
            "properties" => {
              "type" => {
                "type" => "string",
                "const" => surface.type,
              },
              "id" => {
                "type" => "string",
              },
              "meta" => page_meta_ref,
            },
          }
        end
      end

      private

      attr_reader :resource, :components

      def surface = @surface ||= components.surface_for(resource)

      def resource_properties
        properties = {
          "type" => {
            "type" => "string",
            "const" => surface.type,
          },
          "id" => {
            "type" => "string",
          },
        }
        properties["attributes"] = attributes_schema if surface.attributes.any?
        properties["relationships"] = relationships_schema if surface.relationships.any?
        properties["links"] = resource_links_schema if surface.addressable?
        properties["meta"] = page_meta_ref
        properties
      end

      def attributes_schema
        {
          "type" => "object",
          "additionalProperties" => false,
          "properties" =>
            surface
              .attributes
              .sort_by(&:name)
              .to_h { [it.name, TypeSchema.for_attribute(resource, it.declaration)] },
        }
      end

      def relationships_schema
        {
          "type" => "object",
          "additionalProperties" => false,
          "properties" =>
            surface
              .relationships
              .sort_by(&:name)
              .to_h { [it.name, relationship_object_schema(it.declaration)] },
        }
      end

      def relationship_object_schema(declaration)
        required = ["data"]
        properties = { "data" => linkage_data_schema(declaration) }
        if surface.addressable?
          required << "links"
          properties["links"] = relationship_links_schema(declaration)
        end
        {
          "type" => "object",
          "additionalProperties" => false,
          "required" => required,
          "properties" => properties,
        }
      end

      def linkage_data_schema(declaration)
        target_ref = self.class.new(declaration.resource, components:).identifier_ref
        if declaration.to_many?
          { "type" => "array", "items" => target_ref }
        else
          { "oneOf" => [target_ref, { "type" => "null" }] }
        end
      end

      def resource_links_schema
        {
          "type" => "object",
          "additionalProperties" => false,
          "required" => ["self"],
          "properties" => {
            "self" => {
              "type" => "string",
            },
          },
        }
      end

      def relationship_links_schema(declaration)
        properties = { "self" => { "type" => "string" }, "related" => { "type" => "string" } }
        if declaration.to_many?
          properties["prev"] = { "type" => %w[string null] }
          properties["next"] = { "type" => %w[string null] }
        end
        {
          "type" => "object",
          "additionalProperties" => false,
          "required" => %w[self related],
          "properties" => properties,
        }
      end

      def page_meta_ref
        components.schema("PageMeta", source: :page_meta) do
          {
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["page"],
            "properties" => {
              "page" => {
                "type" => "object",
                "additionalProperties" => false,
                "required" => ["cursor"],
                "properties" => {
                  "cursor" => {
                    "type" => "string",
                  },
                },
              },
            },
          }
        end
      end
    end
  end
end
