# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteTheme < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_delete_theme"

        def self.signature
          {
            name: name,
            description:
              "Permanently deletes a theme or theme component. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.delete!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
