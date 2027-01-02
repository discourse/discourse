# frozen_string_literal: true

module JsonApiKit
  class RelationshipsController < EndpointController
    include RelationshipReading
    include RequestInput

    def self.operation_for_relationship(relationship, http_method:)
      operation_class = http_method.get? ? Operation::Linkage : Operation::LinkageWrite
      operation_class.new(resource: declared_resource, relationship:)
    end

    def show = render_linkage
  end
end
