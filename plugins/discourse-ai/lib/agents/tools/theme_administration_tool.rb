# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ThemeAdministrationTool < SiteAdministrationWriteTool
        private

        def administer_theme(&block)
          administer_site(&block)
        rescue ThemeAdministration::Failure => error
          error_response(theme_error(error))
        rescue ActiveRecord::RecordInvalid
          error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_theme"))
        end

        def theme_error(error)
          return I18n.t("discourse_ai.ai_bot.site_administration.invalid_theme") if error.code.nil?

          if error.code.in?(%i[theme_code_compile_failed theme_code_js_invalid])
            return I18n.t("discourse_ai.ai_bot.site_administration.theme_compilation_failed")
          end
          if error.code == :theme_archive_changed
            return I18n.t("discourse_ai.reviewables.ai_tool_action.archive_changed")
          end
          if error.code == :theme_source_changed
            return I18n.t("discourse_ai.reviewables.ai_tool_action.theme_source_changed")
          end

          key = error.code.is_a?(String) ? error.code : "mcp.errors.#{error.code}"
          I18n.t(key, **error.details)
        end

        def repository_approval_notice(source)
          I18n.t(
            "discourse_ai.reviewables.ai_tool_action.mutable_repository_approval",
            repository: source.fetch("remote_url"),
            ref:
              source["branch"].presence ||
                I18n.t("discourse_ai.reviewables.ai_tool_action.repository_default_branch"),
          )
        end

        def repository_approval_entry(source)
          {
            label: I18n.t("discourse_ai.reviewables.ai_tool_action.repository_approval_label"),
            value: repository_approval_notice(source),
          }
        end

        def ensure_mutable_repository_approved!
          return if context.reviewable_id && parameters[:repository_approval].present?

          raise ThemeAdministration::Failure.new(
                  "discourse_ai.reviewables.ai_tool_action.mutable_repository_reapproval_required",
                )
        end

        def theme_summary(theme)
          {
            id: theme.id,
            name: theme.name,
            component: theme.component,
            enabled: theme.enabled,
            default: theme.default?,
            remote_theme_id: theme.remote_theme_id,
          }
        end
      end
    end
  end
end
