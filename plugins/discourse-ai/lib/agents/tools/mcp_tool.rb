# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      # An agent tool that runs the same operation as one MCP tool, under the
      # MCP tool's name and input schema.
      class McpTool < Tool
        LEGACY_NAME = nil
        NO_ROOM = { status: "error", error: "no_room" }.freeze

        def self.name
          mcp_tool.identifier
        end

        def self.translation_key
          self::LEGACY_NAME
        end

        def self.mcp_tool
          DiscourseMcp.registry.find(:tool, self::MCP_IDENTIFIER)
        end

        def self.available_on_site?
          mcp_tool.available?
        end

        def self.mcp_parameters(*fields)
          schema = mcp_tool.input_schema
          fields.map do |field|
            name = field.to_s
            property = schema.fetch("properties").fetch(name)
            {
              name:,
              **property.slice("type", "description", "enum").symbolize_keys,
              required: schema.fetch("required").include?(name),
            }
          end
        end

        # For inputs that a parameter list can't express, such as objects. Leaves
        # out MCP confirmation fields, which agent approval replaces.
        def self.mcp_json_schema(without: [])
          schema = mcp_tool.input_schema.deep_dup
          without = without.map(&:to_s)
          schema["properties"] = schema.fetch("properties").except(*without)
          schema["required"] = schema.fetch("required", []) - without
          schema
        end

        # The schema that model arguments must match. Usually the schema the model sees.
        def self.arguments_schema
          signature.fetch(:json_schema)
        end

        private

        # For fit_result when nothing whole fits. The fixed form is shorter than the
        # guard's smallest limit, so the guard never cuts the original result instead.
        def no_room(fits)
          message = error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.no_room"))
          fits.call(message) ? message : NO_ROOM
        end

        def mcp_operation
          self.class.mcp_tool.implementation
        end

        # The MCP server checks arguments against the schema before a tool runs,
        # but model calls reach the tool unchecked.
        def mcp_arguments
          arguments = parameters.to_h.deep_stringify_keys
          schema = self.class.arguments_schema
          errors = JSONSchemer.schema(schema).validate(arguments).first(5)
          if errors.any?
            # the schema library's own text names missing keys and expected types
            problems = errors.map { |error| error["error"] }.uniq.join("; ")
            raise DiscourseMcp::ToolError,
                  I18n.t("discourse_ai.ai_bot.mcp_tool.invalid_arguments", problems:)
          end
          arguments
        end
      end
    end
  end
end
