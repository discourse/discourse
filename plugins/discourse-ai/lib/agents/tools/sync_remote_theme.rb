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
          entries = super.reject { |param| param[:label] == "expected_remote_url" }
          extras = []
          url =
            if context&.reviewable_id.present?
              parameters[:expected_remote_url].presence || remote_theme_url
            else
              remote_theme_url
            end
          if url
            extras << {
              label: "remote_url",
              value: self.class.redact_approval_parameter("remote_url", url),
            }
          end
          extras << { label: "migrations", value: "will run" } if parameters[:action] == "update"
          [*entries, *extras]
        end

        private

        def check(arguments, guardian)
          if context&.reviewable_id.blank? && arguments.key?("expected_remote_url")
            return(
              error_response(
                I18n.t(
                  "discourse_ai.ai_bot.mcp_tool.invalid_arguments",
                  problems: "expected_remote_url is not allowed",
                ),
              )
            )
          end

          theme =
            DiscourseMcp::Tools::ThemeManagementSupport.find!(guardian, arguments.fetch("theme_id"))
          remote = theme.remote_theme
          if !remote&.is_git? || remote.remote_url.blank?
            return error_response(I18n.t("mcp.errors.theme_not_remote"))
          end

          nil
        end

        def remote_theme_url
          return @remote_theme_url if defined?(@remote_theme_url)
          return @remote_theme_url = nil if parameters[:theme_id].blank?
          return @remote_theme_url = nil if !self.class.authorized_guardian?(actor_guardian)

          @remote_theme_url =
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
