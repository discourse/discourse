# frozen_string_literal: true

module DiscourseAi
  module Admin
    class FormTemplateTranslationSuggestionsController < ::Admin::AdminController
      requires_plugin "discourse-ai"

      def create
        guardian.ensure_can_localize_form_templates!
        if !Translation::FormTemplateLocalizer.enabled?
          return(
            render_json_error(
              I18n.t("discourse_ai.form_template_translation.unavailable"),
              status: :unprocessable_entity,
            )
          )
        end

        form_template = FormTemplate.find(params.expect(:form_template_id))
        locale = params.expect(:locale).to_s.tr("-", "_")
        if form_template.locale.blank? || !Translation.locales.include?(locale) ||
             LocaleNormalizer.is_same?(form_template.locale, locale)
          raise Discourse::InvalidParameters.new(:locale)
        end

        user = current_user
        revision = params.expect(:revision)
        keys = params.expect(keys: []) if params.key?(:keys)
        hijack do
          if revision != FormTemplateTranslations.new(form_template).revision
            next(
              render_json_error(
                I18n.t("form_templates.errors.stale_translation"),
                status: :conflict,
              )
            )
          end
          result =
            Translation::FormTemplateLocalizer.new(form_template, locale, user:).suggest(keys:)
          if !Translation::FormTemplateLocalizer.enabled?
            render_json_error(
              I18n.t("discourse_ai.form_template_translation.unavailable"),
              status: :unprocessable_entity,
            )
          elsif revision == FormTemplateTranslations.new(form_template.reload).revision
            render json: result
          else
            render_json_error(I18n.t("form_templates.errors.stale_translation"), status: :conflict)
          end
        rescue Translation::FormTemplateLocalizer::InvalidResponse
          render_json_error(
            I18n.t("discourse_ai.form_template_translation.invalid_response"),
            status: :unprocessable_entity,
          )
        rescue Discourse::InvalidParameters => error
          render_json_error(I18n.t("invalid_params", message: error.message), status: :bad_request)
        end
      end
    end
  end
end
