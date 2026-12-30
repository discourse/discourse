# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class InstallTheme < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_install_theme"

        def self.signature
          {
            name: name,
            description:
              "Installs a theme or theme component from a remote Git URL or a base64-encoded zip/tar.gz archive. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        def approval_parameters
          entries = super
          if parameters[:remote_url].present? || parameters[:run_migrations] == true
            entries = [*entries, { label: "migrations", value: "will run" }]
          end
          entries
        end

        private

        def perform(arguments, guardian)
          mcp_operation.install!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
