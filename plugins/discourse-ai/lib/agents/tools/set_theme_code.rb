# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetThemeCode < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_set_theme_code"

        def self.signature
          {
            name: name,
            description:
              "Replaces CSS and/or JavaScript on an editable theme and compiles it to check syntax. Needs an administrator's approval. Read the theme first to get expected_code_revision. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.set!(arguments, guardian:)
        end
      end
    end
  end
end
