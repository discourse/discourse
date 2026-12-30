# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateThemeSetting < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_update_theme_setting"

        def self.signature
          {
            name: name,
            description:
              "Updates or reverts a single setting on a theme or theme component. Needs an administrator's approval. Administrators only.",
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
