# frozen_string_literal: true

module JsonApiKit
  module Adapters
    class ActiveRecord < Adapter
      class Association
        RAW_KEY = ActiveModel::Type::Value.new.freeze
        private_constant :RAW_KEY

        def initialize(scope:, owner_records:, owner_key:, related_key:, owner_key_type: RAW_KEY)
          @scope = scope
          @owner_records = owner_records
          @owner_key = owner_key.to_sym
          @related_key = related_key.to_sym
          @owner_key_type = owner_key_type
        end

        def related_scope = scope.where(related_key => owner_values)

        def to_scoping
          return Scoping::Unpaged.new(related_scope) if unique_per_owner?
          Scoping::PerOwner.new(related_scope, owner_key: related_key)
        end

        def pair(related_records)
          pair_groups(GroupedRecords.new(related_records.group_by { related_value(it) }))
        end

        private

        attr_reader :scope, :owner_records, :owner_key, :related_key, :owner_key_type

        def unique_per_owner? = related_key.to_s == scope.model.primary_key

        def pair_groups(groups)
          owner_records.to_h { [it, groups.for(owner_value(it))] }
        end

        def owner_values = owner_records.filter_map { owner_value(it) }.uniq

        def owner_value(record) = owner_key_type.cast(record.public_send(owner_key))

        def related_value(record) = record.public_send(related_key)
      end
    end
  end
end
