# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class RequestSchema
      class ResourceRequest
        class << self
          def create(resource, components:)
            new(
              resource,
              components:,
              role: "CreateRequest",
              required_fields: ["type"],
              id_schema: false,
            )
          end

          def update(resource, components:)
            new(
              resource,
              components:,
              role: "UpdateRequest",
              required_fields: %w[type id],
              id_schema: {
                "type" => "string",
              },
            )
          end
        end

        attr_reader :resource, :role

        def initialize(resource, components:, role:, required_fields:, id_schema:)
          @resource = resource
          @components = components
          @role = role
          @required_fields = required_fields
          @id_schema = id_schema
        end

        def data_schema
          {
            "type" => "object",
            "required" => required_fields,
            "properties" => {
              "type" => {
                "type" => "string",
                "const" => surface.type,
              },
              "id" => id_schema,
              "attributes" => attributes_schema,
              "relationships" => relationships_schema,
            },
          }
        end

        private

        attr_reader :components, :required_fields, :id_schema

        def surface = @surface ||= components.surface_for(resource)

        def attributes_schema
          { "type" => "object", "properties" => attributes_properties.presence }.compact
        end

        def attributes_properties
          writable_attributes.merge(forbidden_attributes).sort.to_h
        end

        def writable_attributes
          writable_members(surface.attributes).to_h do
            [it.name, TypeSchema.for_attribute(resource, it.declaration, nullable: true)]
          end
        end

        def forbidden_attributes
          surface.relationship_parameter_names.to_h { [it, false] }
        end

        def relationships_schema
          {
            "type" => "object",
            "additionalProperties" => false,
            "properties" => relationships_properties,
          }
        end

        def relationships_properties
          writable_members(surface.relationships).to_h { [it.name, relationship_schema(it)] }
        end

        def relationship_schema(member)
          {
            "type" => "object",
            "required" => ["data"],
            "properties" => {
              "data" => Linkage.new(member.declaration, components:).data_schema,
            },
          }
        end

        def writable_members(members)
          members.select { it.declaration.writable? }.sort_by(&:name)
        end
      end
    end
  end
end
