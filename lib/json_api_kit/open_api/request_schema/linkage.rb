# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class RequestSchema
      class Linkage
        def initialize(relationship, components:)
          @relationship = relationship
          @components = components
        end

        def resource = relationship.resource

        def role = relationship.to_many? ? "ToManyLinkageRequest" : "ToOneLinkageRequest"

        def data_schema = DataForm.for_relationship(relationship).wrap(identifier_schema)

        private

        attr_reader :relationship, :components

        def target_surface = components.surface_for(resource)

        def identifier_schema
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
end
