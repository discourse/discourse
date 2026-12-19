# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class TypeSchema
      class Translation
        BUILT_IN_TYPES = {
          ActiveModel::Type::ImmutableString => { "type" => "string" }.freeze,
          ActiveSupportTypeExtensions::Symbol => { "type" => "string" }.freeze,
          ActiveModel::Type::BigInteger => { "type" => "integer", "format" => "int64" }.freeze,
          ActiveModel::Type::Integer => { "type" => "integer" }.freeze,
          ActiveModel::Type::Float => { "type" => "number" }.freeze,
          ActiveModel::Type::Decimal => { "type" => "string" }.freeze,
          ActiveModel::Type::Boolean => { "type" => "boolean" }.freeze,
          ActiveModel::Type::Date => { "type" => "string", "format" => "date" }.freeze,
          ActiveModel::Type::DateTime => { "type" => "string", "format" => "date-time" }.freeze,
          ActiveModel::Type::Time => { "type" => "string", "format" => "date-time" }.freeze,
          ActiveSupportTypeExtensions::Hash => { "type" => "object" }.freeze,
          ActiveSupportTypeExtensions::JSON => {}.freeze,
        }.freeze
        private_constant :BUILT_IN_TYPES

        class << self
          def for(type) = new(type).to_h
        end

        def initialize(type)
          @type = type
        end

        def to_h
          raise Unregistered, "attribute has no declared type." if type.nil?
          return array_schema if type.is_a?(ActiveSupportTypeExtensions::Array)

          built_in_schema
        end

        private

        attr_reader :type

        def array_schema
          raise Unregistered, "array type requires element_type." if type.element_type.nil?

          { "type" => "array", "items" => self.class.for(type.element_type) }
        end

        def built_in_schema
          raise Unregistered, "unsupported attribute type #{type.class}." unless ancestor

          BUILT_IN_TYPES.fetch(ancestor).dup
        end

        def ancestor = @ancestor ||= type.class.ancestors.find { BUILT_IN_TYPES.key?(it) }
      end
    end
  end
end
