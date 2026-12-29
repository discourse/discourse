# frozen_string_literal: true

module JsonApiKit
  module Adapters
    class ActiveRecord < Adapter
      class RelatedRecords
        class ToOne < RelatedRecords
          def scope = Scoping::ToOne.new(association.related_scope, association:)

          private

          def association
            @association ||=
              owner_resource.association_for(relationship, owners) do
                Association.new(
                  scope: resource.model.all,
                  owner_records: owners,
                  owner_key: relationship.parameter_name,
                  related_key: resource.schema.primary_key,
                  owner_key_type: resource.identifier_type,
                )
              end
          end

          def sideload_scope = Scoping::ToOne.new(association.to_scoping, association:)

          def pair(records) = association.pair(records).transform_values { it.first(1) }
        end
      end
    end
  end
end
