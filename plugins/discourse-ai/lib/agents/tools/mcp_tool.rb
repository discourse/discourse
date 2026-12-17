# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      # An agent tool that runs the same operation as one MCP tool, under the
      # MCP tool's name and input schema.
      class McpTool < Tool
        LEGACY_NAME = nil

        def self.name
          mcp_tool.identifier
        end

        def self.translation_key
          self::LEGACY_NAME
        end

        def self.mcp_tool
          DiscourseMcp.registry.find(:tool, self::MCP_IDENTIFIER)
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

        private

        def mcp_operation
          self.class.mcp_tool.implementation
        end
      end
    end
  end
end
