# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class McpBackedTool < Tool
        def self.name
          mcp_tool.identifier
        end

        def self.mcp_tool
          DiscourseMcp.registry.find(:tool, self::MCP_IDENTIFIER)
        end

        def self.mcp_parameters(*fields, descriptions: {})
          schema = mcp_tool.input_schema
          fields.map do |field|
            name = field.to_s
            property = schema.fetch("properties").fetch(name)
            {
              name:,
              type: property.fetch("type"),
              description: descriptions.fetch(field.to_sym) { property["description"] },
              required: schema.fetch("required").include?(name),
            }
          end
        end

        protected

        def operation
          self.class.mcp_tool.implementation
        end
      end
    end
  end
end
