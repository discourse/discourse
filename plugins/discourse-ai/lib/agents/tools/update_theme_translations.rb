# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateThemeTranslations < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_update_theme_translations"

        def self.signature
          {
            name: name,
            description:
              "Updates translation overrides for a theme or theme component in a specific locale. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.update!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
