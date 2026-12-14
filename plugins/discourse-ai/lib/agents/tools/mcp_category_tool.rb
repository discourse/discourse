# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class McpCategoryTool < Tool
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

        def self.category_parameters(*fields)
          schema = mcp_tool.input_schema
          fields.map do |field|
            name = field.to_s
            property = schema.fetch("properties").fetch(name)
            {
              name:,
              **property.slice("type", "description").symbolize_keys,
              required: schema.fetch("required").include?(name),
            }
          end
        end

        private

        def category
          @category ||= DiscourseMcp::Tools::CategorySupport.find_category(parameters[:category_id])
          @category if guardian.can_see_category?(@category)
        end

        def category_operation
          self.class.mcp_tool.implementation
        end
      end
    end
  end
end
