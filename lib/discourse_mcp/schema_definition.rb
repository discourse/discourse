# frozen_string_literal: true

module DiscourseMcp
  module SchemaDefinition
    ANY = {}.freeze
    STRING = { type: "string" }.freeze
    INTEGER = { type: "integer" }.freeze
    BOOLEAN = { type: "boolean" }.freeze
    STRING_OR_NULL = { type: %w[string null] }.freeze
    INTEGER_OR_NULL = { type: %w[integer null] }.freeze
    BOOLEAN_OR_NULL = { type: %w[boolean null] }.freeze
    ARRAY = { type: "array" }.freeze
    STRING_ARRAY = { type: "array", items: STRING }.freeze
    OBJECT_ARRAY = { type: "array", items: { type: "object" } }.freeze
    OBJECT = { type: "object" }.freeze

    module_function

    def string(min_length: nil, max_length: nil, format: nil, nullable: false, **keywords)
      schema = nullable ? STRING_OR_NULL : STRING
      schema.merge({ minLength: min_length, maxLength: max_length, format: }.compact, keywords)
    end

    def integer(minimum: nil, maximum: nil, nullable: false, **keywords)
      schema = nullable ? INTEGER_OR_NULL : INTEGER
      schema.merge({ minimum:, maximum: }.compact, keywords)
    end

    def array(items:, min_items: nil, max_items: nil, unique_items: nil)
      ARRAY.merge(
        { items:, minItems: min_items, maxItems: max_items, uniqueItems: unique_items }.compact,
      )
    end

    def object(optional: [], required: nil, **properties)
      {
        type: "object",
        properties:,
        required: required || (properties.keys.map(&:to_s) - optional),
        additionalProperties: false,
      }
    end

    EMPTY_INPUT = object.except(:properties, :required).freeze
  end

  OutputSchema = SchemaDefinition
end
