# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class ResourceSchema
      class Relationship
        def initialize(declaration, surface:, components:)
          @declaration = declaration
          @surface = surface
          @components = components
          @form = DataForm.for_relationship(declaration)
        end

        def to_h = OpenApi.closed_object(properties, required: properties.keys)

        private

        attr_reader :declaration, :surface, :components, :form

        def properties
          @properties ||= { "data" => data_schema, "links" => links_schema }.compact
        end

        def data_schema = form.wrap(identifier_ref)

        def identifier_ref = ResourceSchema.new(declaration.resource, components:).identifier_ref

        def links_schema
          return unless surface.addressable?

          OpenApi.closed_object(link_properties, required: %w[self related])
        end

        def link_properties
          { "self" => { "type" => "string" }, "related" => { "type" => "string" } }.merge(
            form.pagination_links,
          )
        end
      end
    end
  end
end
