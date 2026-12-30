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

        def parameters_for_approval
          if parameters[:remote_url].present? && !parameters.key?(:run_migrations)
            parameters.merge(run_migrations: true)
          else
            parameters
          end
        end

        def approval_parameters
          entries = super
          if (parameters[:remote_url].present? || parameters[:run_migrations] == true) &&
               entries.none? { |param| param[:label] == "run_migrations" }
            entries = [*entries, { label: "run_migrations", value: "true" }]
          end
          entries
        end

        private

        def check(arguments, guardian)
          if arguments["remote_url"].present? && arguments["run_migrations"] == false
            return error_response(I18n.t("mcp.errors.theme_repository_migrations_required"))
          end

          super
        end

        def perform(arguments, guardian)
          mcp_operation.install!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
