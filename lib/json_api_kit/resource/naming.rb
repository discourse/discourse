# frozen_string_literal: true

module JsonApiKit
  class Resource
    module Naming
      extend ActiveSupport::Concern

      MissingDeclaration = Class.new(StandardError)

      NAMING = /\A(?<path>(?:\w+::)*(?<subject>\w+))Resource\z/
      private_constant :NAMING

      included do
        class_attribute :declared_model,
                        :declared_type,
                        :declared_namespace,
                        instance_accessor: false,
                        instance_predicate: false
        class_attribute :declared_addressable,
                        default: true,
                        instance_accessor: false,
                        instance_predicate: false
        private_class_method :declared_model,
                             :declared_model=,
                             :declared_type,
                             :declared_type=,
                             :declared_namespace,
                             :declared_namespace=,
                             :declared_addressable,
                             :declared_addressable=
      end

      class_methods do
        delegate :schema, to: :adapter_definition

        def identifier_type = IdentifierType.new(adapter_definition.identifier_type)

        def model(declaration = nil)
          return resolved_model unless declaration
          @resolved_model = nil
          self.declared_model = declaration
        end

        def type(declaration = nil)
          return declared_type || inferred_type unless declaration
          self.declared_type = declaration.to_s
        end

        def namespace(declaration = nil)
          return declared_namespace unless declaration
          self.declared_namespace = declaration.to_s
        end

        def addressable(value)
          raise ArgumentError, "addressable must be true or false." if [true, false].exclude?(value)
          self.declared_addressable = value
        end

        def addressable? = declared_addressable

        private

        def resolved_model = @resolved_model ||= model_for(declared_model || name_parts[:path])

        def model_for(model)
          model.to_s.camelize.safe_constantize or raise MissingDeclaration, no_model(model)
        end

        def inferred_type = @inferred_type ||= name_parts[:subject].underscore.pluralize

        def name_parts
          name&.match(NAMING) or raise MissingDeclaration, nothing_to_infer_from
        end

        def no_model(model)
          "Cannot resolve model #{model.to_s.camelize} for #{self}. Declare `model SomeModel`."
        end

        def nothing_to_infer_from
          "Cannot infer a model or resource type from #{inspect}. " \
            "Declare `model SomeModel` and `type :things`."
        end
      end

      delegate :model, :type, :namespace, :identifier_type, :addressable?, to: :class
      delegate :schema, to: :adapter
    end
  end
end
