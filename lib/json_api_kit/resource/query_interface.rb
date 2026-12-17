# frozen_string_literal: true

module JsonApiKit
  class Resource
    module QueryInterface
      extend ActiveSupport::Concern

      included do
        class_attribute :declared_scope, instance_accessor: false, instance_predicate: false
        private_class_method :declared_scope, :declared_scope=
      end

      class_methods do
        def scope(&block)
          self.declared_scope = block
        end

        def scope_definition = declared_scope

        def scope_for(guardian)
          new(guardian:).scope_for(guardian)
        end

        def all(params = {}, guardian:, scoped_to: nil, edition: Edition.current)
          new(guardian:, edition:).all(params, scoped_to:)
        end

        def find(id, params = {}, guardian:, edition: Edition.current)
          new(guardian:, edition:).find(id, params)
        end
      end

      delegate :scope_definition, to: :class
      delegate :scope_for,
               :record_for,
               :related_scope,
               :related_records,
               :association_for,
               to: :adapter
      delegate :default_sorts, to: :edition, private: true

      def current_values(id) = CurrentValues.new(self, id:)

      def all(params = {}, scoped_to: nil)
        adapter.all(
          Request::Collection.new(
            Request::Input.with_defaults(params, resource: self, default_sorts:),
            guardian:,
            edition:,
          ),
          scoped_to:,
        )
      end

      def find(id, params = {})
        adapter.find(
          Request::Individual.new(
            Request::Input.with_defaults(params, resource: self, default_sorts:).merge(id:),
            guardian:,
            edition:,
          ),
        )
      end
    end
  end
end
