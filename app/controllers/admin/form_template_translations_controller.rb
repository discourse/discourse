# frozen_string_literal: true

class Admin::FormTemplateTranslationsController < Admin::StaffController
  before_action :ensure_can_localize_form_templates

  def show
    form_template = FormTemplate.find(params[:id])
    service = FormTemplateTranslations.new(form_template)
    locale = requested_locale if params.key?(:locale)
    localizations = form_template.localizations.to_a
    localization = localizations.find { |record| record.locale == locale }

    render json:
             (locale ? payload(service, localization, form_template, locale) : {}).merge(
               locales: localizations.to_h { |record| [record.locale, service.status(record)] },
             )
  end

  def update
    form_template = FormTemplate.find(params[:id])
    service = FormTemplateTranslations.new(form_template)
    changes = params.expect(changes: [%i[key text version]])
    locale = requested_locale
    localization = service.save_manual!(locale:, revision: params.require(:revision), changes:)
    render json:
             payload(service, localization, form_template, locale).merge(
               status: service.status(localization),
             )
  rescue FormTemplateTranslations::Stale
    render_json_error(I18n.t("form_templates.errors.stale_translation"), status: :conflict)
  end

  def preview
    form_template = FormTemplate.find(params[:id])
    answers = params.expect(:answers)
    if !answers.is_a?(String) || answers.bytesize > 1.megabyte
      raise Discourse::InvalidParameters.new(:answers)
    end
    render json: { raw: FormTemplateTranslations.new(form_template).render_output(answers) }
  rescue Liquid::Error
    render_json_error(I18n.t("form_templates.output_unavailable"), status: :unprocessable_entity)
  end

  private

  def ensure_can_localize_form_templates
    guardian.ensure_can_localize_form_templates!
  end

  def requested_locale
    locale = params.expect(:locale).to_s.tr("-", "_")
    if !LocaleSiteSetting.supported_locales.include?(locale)
      raise Discourse::InvalidParameters.new(:locale)
    end

    locale
  end

  def payload(service, localization, form_template, locale)
    DiscoursePluginRegistry.apply_modifier(
      :form_template_translation_payload,
      { entries: service.editor_entries(localization), revision: service.revision },
      form_template,
      locale,
    )
  end
end
