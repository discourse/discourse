# frozen_string_literal: true

module JsonApiKit
  class Request
    class Input
      class << self
        def contract_class
          raise NotImplementedError, "#{self} must implement .contract_class."
        end

        def with_defaults(parameters, resource:, default_sorts:)
          parameters.to_h.stringify_keys.then do |params|
            return params unless params["sort"].nil?
            params.merge("sort" => default_sorts.for(resource.class))
          end
        end
      end

      def initialize(raw, resource:, edition:)
        @resource = resource
        @edition = edition
        @parameters =
          Parameters.new(
            raw.to_hash.deep_stringify_keys,
            resource:,
            glossary:,
            families: contract_class.attribute_names,
          )
      end

      delegate :invalid?, :refusals, to: :contract
      delegate :fieldsets, to: :parameters

      def to_h = contract.to_hash

      private

      attr_reader :resource, :edition, :parameters

      delegate :contract_class, to: :class, private: true
      delegate :glossary, :default_sorts, to: :edition, private: true

      def contract = @contract ||= contract_class.for(contract_parameters, resource:, glossary:)

      def contract_parameters = parameters.to_h
    end
  end
end
