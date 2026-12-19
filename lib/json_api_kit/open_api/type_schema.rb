# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class TypeSchema
      Unregistered = Class.new(Error)

      class << self
        def for_attribute(resource, declaration, nullable: declaration.nullable?)
          new(declaration.type, nullable:).to_h
        rescue Unregistered => error
          raise Unregistered, "#{resource}##{declaration.name}: #{error.message}"
        end
      end

      def initialize(type, nullable: false)
        @type = type
        @nullable = nullable
      end

      def to_h = apply_nullability(Translation.for(type))

      private

      attr_reader :type, :nullable

      def apply_nullability(schema)
        return nullable ? {} : { "not" => { "type" => "null" } } if schema.empty?
        return schema unless nullable

        schema.merge("type" => [schema.fetch("type"), "null"])
      end
    end
  end
end
