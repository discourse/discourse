# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class TypeTranslation
      Unregistered = Class.new(Error)

      class Result
        attr_reader :ts_type, :helper_imports

        def initialize(ts_type:, helper_imports: [])
          @ts_type = ts_type
          @helper_imports = helper_imports.freeze
        end

        def array = Result.new(ts_type: "#{ts_type}[]", helper_imports:)

        def nullable = Result.new(ts_type: "#{ts_type} | null", helper_imports:)

        def non_nullable = self
      end

      class JsonResult < Result
        JSON_VALUE_IMPORT = [HelperImport.type("JsonValue")].freeze
        private_constant :JSON_VALUE_IMPORT

        def initialize
          super(ts_type: "JsonValue", helper_imports: JSON_VALUE_IMPORT)
        end

        def nullable = self

        def non_nullable = Result.new(ts_type: "NonNullable<JsonValue>", helper_imports:)
      end
      private_constant :JsonResult

      BUILT_IN_TYPES =
        {
          ActiveModel::Type::ImmutableString => "string",
          ActiveSupportTypeExtensions::Symbol => "string",
          ActiveModel::Type::BigInteger => "number",
          ActiveModel::Type::Integer => "number",
          ActiveModel::Type::Float => "number",
          ActiveModel::Type::Decimal => "string",
          ActiveModel::Type::Boolean => "boolean",
          ActiveModel::Type::Date => "string",
          ActiveModel::Type::DateTime => "string",
          ActiveModel::Type::Time => "string",
          ActiveSupportTypeExtensions::Hash => "Record<string, unknown>",
        }.transform_values { Result.new(ts_type: it).freeze }
          .merge(ActiveSupportTypeExtensions::JSON => JsonResult.new.freeze)
          .freeze
      private_constant :BUILT_IN_TYPES

      def self.for_attribute(resource, declaration) = new(resource, declaration).result

      private_class_method :new

      def initialize(resource, declaration)
        @resource = resource
        @declaration = declaration
      end

      def result
        attribute_type = translate(declaration.type)
        declaration.nullable? ? attribute_type.nullable : attribute_type.non_nullable
      end

      private

      attr_reader :resource, :declaration

      def translate(type)
        raise Unregistered, error_message("has no declared type.") if type.nil?
        return translate_array(type) if type.is_a?(ActiveSupportTypeExtensions::Array)

        translate_built_in(type)
      end

      def translate_array(type)
        if type.element_type.nil?
          raise Unregistered, error_message("array type requires element_type.")
        end

        translate(type.element_type).array
      end

      def translate_built_in(type)
        ancestor = type.class.ancestors.detect { BUILT_IN_TYPES.key?(it) }
        unless ancestor
          raise Unregistered, error_message("uses unsupported attribute type #{type.class}.")
        end

        BUILT_IN_TYPES.fetch(ancestor)
      end

      def error_message(detail) = "#{resource}##{declaration.name}: #{detail}"
    end
  end
end
