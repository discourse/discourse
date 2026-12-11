# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class TypeSchema
      Unregistered = Class.new(Error)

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

      def self.for_attribute(resource, declaration, nullable: declaration.nullable?)
        new(declaration.type, nullable:).to_h
      rescue Unregistered => error
        raise Unregistered, "#{resource}##{declaration.name}: #{error.message}"
      end

      def initialize(type, nullable: false)
        @type = type
        @nullable = nullable
      end

      def to_h
        apply_nullability(translate(type))
      end

      private

      attr_reader :type, :nullable

      def translate(attribute_type)
        raise Unregistered, "attribute has no declared type." if attribute_type.nil?

        if attribute_type.is_a?(ActiveSupportTypeExtensions::Array)
          return { "type" => "array", "items" => translate_element(attribute_type.element_type) }
        end

        ancestor = attribute_type.class.ancestors.find { BUILT_IN_TYPES.key?(it) }
        raise Unregistered, "unsupported attribute type #{attribute_type.class}." unless ancestor

        BUILT_IN_TYPES.fetch(ancestor).dup
      end

      def translate_element(element_type)
        raise Unregistered, "array type requires element_type." if element_type.nil?

        translate(element_type)
      end

      def apply_nullability(schema)
        return nullable ? {} : { "not" => { "type" => "null" } } if schema.empty?
        return schema unless nullable

        schema.merge("type" => [schema.fetch("type"), "null"])
      end
    end
  end
end
