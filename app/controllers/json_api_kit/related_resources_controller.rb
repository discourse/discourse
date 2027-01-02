# frozen_string_literal: true

module JsonApiKit
  class RelatedResourcesController < EndpointController
    include RelationshipReading

    def self.operation_for_relationship(relationship, http_method:)
      Operation::RelatedResources.new(resource: declared_resource, relationship:)
    end

    def index = render_related_resources

    def show = render_related_resources
  end
end
