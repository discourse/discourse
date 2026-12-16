# frozen_string_literal: true

class Admin::FormTemplateTranslationsController < Admin::AdminController
  before_action :ensure_translations_enabled

  def show
    render_translations(FormTemplate.includes(:localizations).find(params[:id]))
  end

  def update
    form_template = FormTemplate.find(params[:id])
    source_locale = params[:source_locale]
    if !source_locale.nil? && !source_locale.is_a?(String)
      raise Discourse::InvalidParameters.new(:source_locale)
    end

    FormTemplate::TranslationSaver.call(
      form_template:,
      locale: params.require(:locale),
      source_locale:,
      changes:
        params.permit(changes: %i[field_id attribute choice text source]).fetch(:changes, []),
    )
    render_translations(form_template.reload)
  rescue FormTemplate::TranslationSaver::Outdated
    render_json_error(I18n.t("form_templates.errors.translations_outdated"), status: :conflict)
  end

  def destroy
    form_template = FormTemplate.find(params[:id])
    form_template.localizations.find_by!(locale: params.require(:locale)).destroy!
    render_translations(form_template.reload)
  end

  private

  def render_translations(form_template)
    render_serialized(form_template, FormTemplateTranslationsSerializer, root: "form_template")
  end

  def ensure_translations_enabled
    if !SiteSetting.enable_form_templates || !SiteSetting.content_localization_enabled
      raise Discourse::InvalidAccess.new
    end
  end
end
