# frozen_string_literal: true

module DiscourseAi
  module Completions
    class ToolDefinition
      class ParameterDefinition
        ALLOWED_TYPES = %i[string boolean integer array number].freeze
        ALLOWED_KEYS = %i[name description type required enum item_type].freeze

        attr_reader :name, :description, :type, :required, :enum, :item_type

        def self.from_hash(hash)
          extra_keys = hash.keys - ALLOWED_KEYS
          if !extra_keys.empty?
            raise ArgumentError, "Unexpected keys in parameter definition: #{extra_keys}"
          end

          new(
            name: hash[:name],
            description: hash[:description],
            type: hash[:type],
            required: hash[:required],
            enum: hash[:enum],
            item_type: hash[:item_type],
          )
        end

        def initialize(name:, description:, type:, required: false, enum: nil, item_type: nil)
          raise ArgumentError, "name must be a string" if !name.is_a?(String) || name.empty?

          if !description.is_a?(String) || description.empty?
            raise ArgumentError, "description must be a string"
          end

          type_sym = type.to_sym

          if !ALLOWED_TYPES.include?(type_sym)
            raise ArgumentError, "type must be one of: #{ALLOWED_TYPES.join(", ")}"
          end

          # Validate enum if provided
          if enum
            raise ArgumentError, "enum must be an array" if !enum.is_a?(Array)

            # Validate enum entries match the specified type
            enum.each do |value|
              case type_sym
              when :string
                if !value.is_a?(String)
                  raise ArgumentError, "enum values must be strings for type 'string'"
                end
              when :boolean
                if ![true, false].include?(value)
                  raise ArgumentError, "enum values must be booleans for type 'boolean'"
                end
              when :integer
                if !value.is_a?(Integer)
                  raise ArgumentError, "enum values must be integers for type 'integer'"
                end
              when :number
                if !value.is_a?(Numeric)
                  raise ArgumentError, "enum values must be numbers for type 'number'"
                end
              when :array
                if !value.is_a?(Array)
                  raise ArgumentError, "enum values must be arrays for type 'array'"
                end
              end
            end
          end

          if item_type && type_sym != :array
            raise ArgumentError, "item_type can only be specified for array type"
          end

          if item_type
            if !ALLOWED_TYPES.include?(item_type.to_sym)
              raise ArgumentError, "item type must be one of: #{ALLOWED_TYPES.join(", ")}"
            end
          end

          @name = name
          @description = description
          @type = type_sym
          @required = !!required
          @enum = enum
          @item_type = item_type ? item_type.to_sym : nil
        end

        def nullable
          false
        end

        def schema_hint
          nil
        end

        def to_h
          result = { name: @name, description: @description, type: @type, required: @required }
          result[:enum] = @enum if @enum
          result[:item_type] = @item_type if @item_type
          result
        end
      end

      SchemaParameter =
        Data.define(
          :name,
          :description,
          :type,
          :required,
          :enum,
          :item_type,
          :nullable,
          :schema_hint,
        )

      def parameters
        return @parameters unless @json_schema

        @schema_parameters ||= schema_parameters
      end

      def parameters_json_schema
        return @json_schema if @json_schema

        properties = {}
        required = []

        result = { type: "object", properties: properties, required: required }

        parameters.each do |param|
          name = param.name
          required << name if param.required
          properties[name] = { type: param.type, description: param.description }
          properties[name][:items] = { type: param.item_type || :string } if param.type == :array
          properties[name][:enum] = param.enum if param.enum
        end

        result
      end

      attr_reader :name, :description, :json_schema, :legacy_names

      def self.find_by_name(definitions, name)
        definitions = definitions.to_a
        definitions.find { |definition| definition.name == name } ||
          definitions.find { |definition| definition.legacy_names.include?(name) }
      end

      def self.from_hash(hash, legacy_names = [])
        allowed_keys = %i[name description parameters json_schema]
        extra_keys = hash.keys - allowed_keys
        if !extra_keys.empty?
          raise ArgumentError, "Unexpected keys in tool definition: #{extra_keys}"
        end

        if hash[:json_schema]
          return(
            new(
              name: hash[:name],
              description: hash[:description],
              json_schema: hash[:json_schema],
              legacy_names:,
            )
          )
        end

        params = hash[:parameters] || []
        parameter_objects =
          params.map do |param|
            if param.is_a?(Hash)
              ParameterDefinition.from_hash(param)
            else
              param
            end
          end

        new(
          name: hash[:name],
          description: hash[:description],
          parameters: parameter_objects,
          legacy_names:,
        )
      end

      def initialize(name:, description:, parameters: [], json_schema: nil, legacy_names: [])
        raise ArgumentError, "name must be a string" if !name.is_a?(String) || name.empty?

        if !description.is_a?(String) || description.empty?
          raise ArgumentError, "description must be a string"
        end

        @legacy_names = legacy_names
        if json_schema
          @name = name
          @description = description
          @json_schema = json_schema
          return
        end

        raise ArgumentError, "parameters must be an array" if !parameters.is_a?(Array)

        # Check for duplicated parameter names
        param_names = parameters.map { |p| p.name }
        duplicates = param_names.select { |param_name| param_names.count(param_name) > 1 }.uniq
        if !duplicates.empty?
          raise ArgumentError, "Duplicate parameter names found: #{duplicates.join(", ")}"
        end

        @name = name
        @description = description
        @parameters = parameters
      end

      def to_h
        return { name: @name, description: @description, json_schema: @json_schema } if @json_schema
        { name: @name, description: @description, parameters: @parameters.map(&:to_h) }
      end

      def coerce_parameters(params)
        return coerce_schema_parameters(params) if @json_schema

        result = {}

        return result if !params.is_a?(Hash)

        @parameters.each do |param_def|
          param_name = param_def.name.to_sym

          # Skip if parameter is not provided and not required
          next if !params.key?(param_name) && !param_def.required

          # Handle required but missing parameters
          if !params.key?(param_name) && param_def.required
            result[param_name] = nil
            next
          end

          value = params[param_name]

          # For array type, handle item coercion
          if param_def.type == :array
            result[param_name] = coerce_array_value(value, param_def.item_type)
          else
            result[param_name] = coerce_single_value(value, param_def.type)
          end
        end

        result
      end

      private

      def schema_parameters
        return [] unless @json_schema.is_a?(Hash)

        schema = @json_schema.stringify_keys
        properties = schema["properties"]
        return [] unless properties.is_a?(Hash)

        required = Array(schema["required"]).map(&:to_s)
        properties.map do |name, property|
          name = name.to_s
          property = property.is_a?(Hash) ? property.stringify_keys : {}
          type = schema_parameter_type(property) || :string
          SchemaParameter.new(
            name:,
            description: property["description"] || name,
            type:,
            required: required.include?(name),
            enum: property["enum"],
            nullable: Array(property["type"]).include?("null"),
            item_type: (schema_parameter_type(property["items"]) if type == :array),
            schema_hint: schema_hint(property, type),
          )
        end
      end

      def schema_hint(schema, type)
        return if %i[array object json].exclude?(type)
        if type == :array &&
             %i[string integer number boolean].include?(schema_parameter_type(schema["items"]))
          return
        end

        shape = schema_shape(schema)
        hint = "JSON shape: #{shape}."
        hint += " A ? marks an optional key." if shape.include?("?:")
        hint
      end

      def schema_shape(schema)
        return "value" unless schema.is_a?(Hash)
        schema = schema.stringify_keys
        alternatives = schema["oneOf"] || schema["anyOf"]
        if alternatives.is_a?(Array) && alternatives.present?
          return "(#{alternatives.map { |entry| schema_shape(entry) }.join(" or ")})"
        end
        return JSON.generate(schema["const"]) if schema.key?("const")
        if schema["enum"].is_a?(Array) && schema["enum"].present?
          return schema["enum"].map { |entry| JSON.generate(entry) }.join(" or ")
        end

        types = Array(schema["type"])
        shape =
          case schema_parameter_type(schema)
          when :array
            "[#{schema_shape(schema["items"])}]"
          when :object
            fields = schema["properties"]
            if fields.is_a?(Hash) && fields.present?
              required = Array(schema["required"]).map(&:to_s)
              values =
                fields.map do |key, entry|
                  optional = required.include?(key.to_s) ? "" : "?"
                  "#{key}#{optional}: #{schema_shape(entry)}"
                end
              "{#{values.join(", ")}}"
            elsif schema["additionalProperties"].is_a?(Hash)
              "{key: #{schema_shape(schema["additionalProperties"])}}"
            else
              "object"
            end
          else
            return types.join(" or ").presence || "value"
          end
        types.include?("null") ? "#{shape} or null" : shape
      end

      def schema_parameter_type(schema)
        return unless schema.is_a?(Hash)

        schema = schema.stringify_keys
        types = Array(schema["type"]).map(&:to_s) - ["null"]
        if types.one?
          type = types.first
          return type.to_sym if %w[string boolean integer array number object].include?(type)
        end

        return :json if types.size > 1 || schema["anyOf"] || schema["oneOf"]

        case schema["const"]
        when true, false
          :boolean
        when Integer
          :integer
        when Numeric
          :number
        when Array
          :array
        when Hash
          :object
        end
      end

      def coerce_schema_parameters(params)
        return params unless params.is_a?(Hash)

        parameters.each_with_object(params.dup) do |parameter, result|
          key = parameter.name.to_sym
          value = result[key]
          if parameter.type == :array && value.is_a?(Array)
            result[key] = coerce_schema_array(value, parameter.item_type)
            next
          end
          next unless value.is_a?(String)

          if parameter.nullable && value.strip == "null"
            result[key] = nil
            next
          end

          case parameter.type
          when :string
            if parameter.nullable && value.start_with?('"')
              parsed = JSON.parse(value)
              result[key] = parsed if parsed.is_a?(String)
            end
          when :array
            parsed = JSON.parse(value)
            result[key] = coerce_schema_array(parsed, parameter.item_type) if parsed.is_a?(Array)
          when :object
            parsed = JSON.parse(value)
            result[key] = parsed if parsed.is_a?(Hash)
          when :json
            result[key] = JSON.parse(value)
          when :boolean, :integer, :number
            parsed = coerce_single_value(value, parameter.type)
            result[key] = parsed unless parsed.nil?
          end
        rescue JSON::ParserError
          # leave malformed values for the tool to reject
        end
      end

      def coerce_schema_array(values, item_type)
        return values if %i[integer number boolean].exclude?(item_type)

        values.map do |value|
          converted = coerce_single_value(value, item_type) if value.is_a?(String)
          converted.nil? ? value : converted
        end
      end

      def coerce_array_value(value, item_type)
        # Handle non-array input by attempting to parse JSON strings
        if !value.is_a?(Array)
          if value.is_a?(String)
            begin
              parsed = JSON.parse(value)
              value = parsed.is_a?(Array) ? parsed : nil
            rescue JSON::ParserError
              return nil
            end
          else
            return nil
          end
        end

        # No item type specified, return the array as is
        return value if !item_type

        # Coerce each item in the array
        value.map { |item| coerce_single_value(item, item_type) }
      end

      def coerce_single_value(value, type)
        result = nil

        case type
        when :string
          result = value.to_s
        when :integer
          if value.is_a?(Integer)
            result = value
          elsif value.is_a?(Float)
            result = value.to_i
          elsif value.is_a?(String) && value.match?(/\A-?\d+\z/)
            result = value.to_i
          end
        when :number
          if value.is_a?(Numeric)
            result = value.to_f
          elsif value.is_a?(String) && value.match?(/\A-?\d+(\.\d+)?\z/)
            result = value.to_f
          end
        when :boolean
          if value == true || value == false
            result = value
          elsif value.is_a?(String)
            if value.downcase == "true"
              result = true
            elsif value.downcase == "false"
              result = false
            end
          end
        end

        result
      end
    end
  end
end
