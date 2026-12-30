# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateTheme < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_create_theme"

        def self.signature
          {
            name: name,
            description:
              "Creates a theme or theme component. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.create!(arguments, guardian:)
        end
      end
    end
  end
end
