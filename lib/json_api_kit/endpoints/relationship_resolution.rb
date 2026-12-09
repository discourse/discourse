# frozen_string_literal: true

module JsonApiKit
  module Endpoints
    class RelationshipResolution < Resolution
      private

      delegate :declared_relationship,
               :relationship_name_for,
               :operation_for_relationship,
               to: :controller,
               private: true
      delegate :relationship, :relationships, to: :declared_resource, private: true

      def resolve
        return expand_relationships if path.dynamic?(:relationship)

        super
      rescue RelationshipReading::MissingDeclaration, Resource::UnknownRelationship => error
        raise EndpointController::UnsupportedRoute, error.message
      end

      def operation
        @operation ||=
          operation_for_relationship(relationship(relationship_name_for(defaults)), http_method:)
      end

      def expand_relationships
        verify_dynamic_path!
        if compatible_operations.empty?
          raise EndpointController::UnsupportedRoute,
                "no relationship on #{declared_resource} allows #{http_method}."
        end

        compatible_operations.map { endpoint(it, path: relationship_path(it.relationship)) }
      end

      def verify_dynamic_path!
        if declared_relationship.present?
          raise EndpointController::UnsupportedRoute,
                "cannot combine a dynamic :relationship segment with a fixed relationship declaration."
        end
        if path.constrained?(:relationship)
          raise EndpointController::UnsupportedRoute,
                "constrained dynamic :relationship segments are not supported."
        end
      end

      def compatible_operations
        @compatible_operations ||=
          relationships
            .map { operation_for_relationship(it, http_method:) }
            .select { it.compatible_with?(http_method) }
      end

      def relationship_path(relationship) = path.resolve(:relationship, relationship.name.dasherize)
    end
  end
end
