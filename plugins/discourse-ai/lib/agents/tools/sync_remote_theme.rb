# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SyncRemoteTheme < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_sync_remote_theme"

        def self.signature
          {
            name: name,
            description:
              "Checks for updates or updates a remote Git theme from its upstream repository. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: MCP_CONFIRMATION_FIELDS),
          }
        end

        def self.arguments_schema
          mcp_json_schema(without: MCP_CONFIRMATION_FIELDS - %w[expected_remote_url])
        end

        def parameters_for_approval
          url = remote_theme_url
          url ? parameters.merge(expected_remote_url: url) : parameters
        end

        def approval_parameters
          extras = []
          if parameters[:expected_remote_url].blank? && (url = remote_theme_url)
            extras << { label: "remote_url", value: url }
          end
          extras << { label: "migrations", value: "will run" } if parameters[:action] == "update"
          [*super, *extras]
        end

        private

        def check(arguments, guardian)
          theme =
            DiscourseMcp::Tools::ThemeManagementSupport.find!(guardian, arguments.fetch("theme_id"))
          remote = theme.remote_theme
          if !remote&.is_git? || remote.remote_url.blank?
            return error_response(I18n.t("mcp.errors.theme_not_remote"))
          end

          nil
        end

        def remote_theme_url
          return if parameters[:theme_id].blank?
          return if !self.class.authorized_guardian?(actor_guardian)

          ::Theme.find_by(id: parameters[:theme_id])&.remote_theme&.remote_url.presence
        end

        def perform(arguments, guardian)
          if arguments["expected_remote_url"].blank?
            return error_response(I18n.t("mcp.errors.theme_remote_mismatch"))
          end

          mcp_operation.sync!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
