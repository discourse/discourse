# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateTheme < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_update_theme"

        def self.signature
          {
            name: name,
            description:
              "Updates a theme or theme component's metadata, fields, enabled state, default status, or parent/child component links. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.update!(arguments, guardian:)
        end
      end
    end
  end
end
