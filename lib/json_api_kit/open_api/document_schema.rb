# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class DocumentSchema
      Shape = Data.define(:role, :data, :includable, :paginated, :omits_links_when_unaddressable)
      private_constant :Shape

      SHAPES = {
        JsonApiKit::Document::Individual =>
          Shape.new(
            role: "Document",
            data: ->(schema) { schema.resource_ref },
            includable: true,
            paginated: false,
            omits_links_when_unaddressable: true,
          ),
        JsonApiKit::Document::Collection =>
          Shape.new(
            role: "CollectionDocument",
            data: ->(schema) { { "type" => "array", "items" => schema.resource_ref } },
            includable: true,
            paginated: true,
            omits_links_when_unaddressable: false,
          ),
        JsonApiKit::Document::RelatedResource =>
          Shape.new(
            role: "RelatedDocument",
            data: ->(schema) { { "oneOf" => [schema.resource_ref, { "type" => "null" }] } },
            includable: true,
            paginated: false,
            omits_links_when_unaddressable: false,
          ),
        JsonApiKit::Document::Relationship =>
          Shape.new(
            role: "ToManyLinkageDocument",
            data: ->(schema) { { "type" => "array", "items" => schema.identifier_ref } },
            includable: false,
            paginated: true,
            omits_links_when_unaddressable: false,
          ),
        JsonApiKit::Document::Relationship::ToOne =>
          Shape.new(
            role: "ToOneLinkageDocument",
            data: ->(schema) { { "oneOf" => [schema.identifier_ref, { "type" => "null" }] } },
            includable: false,
            paginated: false,
            omits_links_when_unaddressable: false,
          ),
      }.freeze
      private_constant :SHAPES

      def initialize(document_class, resource, components:)
        @shape =
          SHAPES.fetch(document_class) do
            raise ArgumentError, "unsupported document #{document_class}."
          end
        @resource = resource
        @components = components
      end

      def ref
        components.schema_for(resource, shape.role) { envelope }
      end

      private

      attr_reader :shape, :resource, :components

      def surface = @surface ||= components.surface_for(resource)

      def envelope
        properties = { "data" => data_schema, "included" => included_schema }
        required = %w[data included]
        if include_links?
          properties["links"] = document_links_schema
          required << "links"
        end
        {
          "type" => "object",
          "additionalProperties" => false,
          "required" => required,
          "properties" => properties,
        }
      end

      def data_schema = shape.data.call(ResourceSchema.new(resource, components:))

      def included_schema
        targets = shape.includable ? surface.included_resources : []
        return { "type" => "array", "maxItems" => 0 } if targets.empty?

        mapping = discriminator_mapping(targets)
        {
          "type" => "array",
          "items" => {
            "oneOf" => mapping.values.map { { "$ref" => it } },
            "discriminator" => {
              "propertyName" => "type",
              "mapping" => mapping,
            },
          },
        }
      end

      def discriminator_mapping(targets)
        targets
          .sort_by { components.surface_for(it).type }
          .to_h do |target|
            [
              components.surface_for(target).type,
              ResourceSchema.new(target, components:).resource_ref.fetch("$ref"),
            ]
          end
      end

      def include_links? = !shape.omits_links_when_unaddressable || surface.addressable?

      def document_links_schema
        properties = { "self" => document_self_link_ref }
        if shape.paginated
          properties["prev"] = { "type" => %w[string null] }
          properties["next"] = { "type" => %w[string null] }
        end
        {
          "type" => "object",
          "additionalProperties" => false,
          "required" => ["self"],
          "properties" => properties,
        }
      end

      def document_self_link_ref
        components.schema("DocumentSelfLink", source: :document_self_link) do
          {
            "type" => "object",
            "additionalProperties" => false,
            "required" => %w[href type],
            "properties" => {
              "href" => {
                "type" => "string",
              },
              "type" => {
                "type" => "string",
              },
            },
          }
        end
      end
    end
  end
end
