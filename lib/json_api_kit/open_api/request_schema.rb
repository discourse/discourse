# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class RequestSchema
      def initialize(operation, components:)
        @operation = operation
        @components = components
      end

      def ref
        body = operation.body
        if body == Request::Body::Empty
          nil
        elsif body == Request::Body::Update
          resource_request_ref(require_id: true)
        elsif body == Request::Body
          resource_request_ref(require_id: false)
        elsif body == Request::Body::Linkage
          linkage_request_ref
        else
          raise ArgumentError, "unsupported request body #{body}."
        end
      end

      private

      attr_reader :operation, :components

      def resource = operation.subject

      def surface = @surface ||= components.surface_for(resource)

      def resource_request_ref(require_id:)
        role = require_id ? "UpdateRequest" : "CreateRequest"
        components.schema_for(resource, role) do
          request_envelope(resource_data_schema(require_id:))
        end
      end

      def linkage_request_ref
        relationship = operation.relationship
        role = relationship.to_many? ? "ToManyLinkageRequest" : "ToOneLinkageRequest"
        components.schema_for(relationship.resource, role) do
          request_envelope(linkage_data_schema(relationship))
        end
      end

      def request_envelope(data_schema)
        {
          "type" => "object",
          "required" => ["data"],
          "properties" => {
            "data" => data_schema,
            "errors" => false,
          },
        }
      end

      def resource_data_schema(require_id:)
        writable_attributes = attributes_properties
        attributes_schema = { "type" => "object" }
        attributes_schema["properties"] = writable_attributes if writable_attributes.any?

        {
          "type" => "object",
          "required" => require_id ? %w[type id] : ["type"],
          "properties" => {
            "type" => {
              "type" => "string",
              "const" => surface.type,
            },
            "id" => require_id ? { "type" => "string" } : false,
            "attributes" => attributes_schema,
            "relationships" => {
              "type" => "object",
              "additionalProperties" => false,
              "properties" => relationships_properties,
            },
          },
        }
      end

      def attributes_properties
        surface
          .attributes
          .select { it.declaration.writable? }
          .sort_by(&:name)
          .to_h { [it.name, TypeSchema.for_attribute(resource, it.declaration, nullable: true)] }
      end

      def relationships_properties
        surface
          .relationships
          .select { it.declaration.writable? }
          .sort_by(&:name)
          .to_h do |member|
            [
              member.name,
              {
                "type" => "object",
                "required" => ["data"],
                "properties" => {
                  "data" => linkage_data_schema(member.declaration),
                },
              },
            ]
          end
      end

      def linkage_data_schema(declaration)
        identifier = input_identifier_schema(components.surface_for(declaration.resource))
        if declaration.to_many?
          { "type" => "array", "items" => identifier }
        else
          { "oneOf" => [identifier, { "type" => "null" }] }
        end
      end

      def input_identifier_schema(target_surface)
        {
          "type" => "object",
          "required" => %w[type id],
          "properties" => {
            "type" => {
              "type" => "string",
              "const" => target_surface.type,
            },
            "id" => {
              "type" => "string",
            },
          },
        }
      end
    end
  end
end
