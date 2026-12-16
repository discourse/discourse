# frozen_string_literal: true

class Admin::FormTemplatesController < Admin::AdminController
  before_action :ensure_form_templates_enabled

  def index
    form_templates = FormTemplate.all.order(:id)
    render_serialized(form_templates, AdminFormTemplateSerializer, root: "form_templates")
  end

  def new
  end

  def preview
    if params[:id].present? && !params.key?(:name) && !params.key?(:template) &&
         !params.key?(:output_template)
      template = FormTemplate.find(params[:id])
    else
      params.require(:name)
      params.require(:template)

      if params[:id].present?
        template = FormTemplate.find(params[:id])
        template.assign_attributes(params.permit(:name, :template, :output_template))
      else
        template = FormTemplate.new(params.permit(:name, :template, :output_template))
      end

      template.validate!
    end

    template.process!(guardian)
    render_serialized(template, FormTemplateSerializer, root: "form_template")
  end

  def create
    params.require(:name)
    params.require(:template)

    template = FormTemplate.new
    template.save_with_localizations!(template_params, localization_changes)
    render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
  end

  def show
    templates = FormTemplate.all
    templates = templates.includes(:localizations) if SiteSetting.content_localization_enabled
    render_serialized(
      templates.find(params[:id]),
      AdminFormTemplateSerializer,
      root: "form_template",
      include_localizations: SiteSetting.content_localization_enabled,
    )
  end

  def edit
    FormTemplate.find(params[:id])
  end

  def update
    template = FormTemplate.find(params[:id])
    template.save_with_localizations!(template_params, localization_changes)
    render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
  end

  def destroy
    template = FormTemplate.find(params[:id])
    template.destroy!

    render json: success_json
  end

  private

  def template_params
    if SiteSetting.content_localization_enabled && params.key?(:locale) && !params[:locale].nil? &&
         !params[:locale].is_a?(String)
      raise Discourse::InvalidParameters.new(:locale)
    end

    permitted = %i[name template output_template]
    permitted << :locale if SiteSetting.content_localization_enabled
    params.permit(*permitted)
  end

  def localization_changes
    return [] if !SiteSetting.content_localization_enabled || !params.key?(:localizations)

    rows = params[:localizations]
    raise Discourse::InvalidParameters.new(:localizations) if !rows.is_a?(Array)

    changes = rows.map { |row| parse_localization_change(row) }
    ids = changes.filter_map { |change| change[:id] }
    locales = changes.filter_map { |change| change[:locale] }
    if ids.uniq != ids || locales.uniq != locales
      raise Discourse::InvalidParameters.new(:localizations)
    end

    changes
  end

  def parse_localization_change(row)
    invalid = Discourse::InvalidParameters.new(:localizations)
    raise invalid if !row.is_a?(ActionController::Parameters)

    id =
      if row.key?(:id)
        value = row[:id]
        raise invalid if !value.is_a?(Integer) && !value.is_a?(String)
        parsed = Integer(value.to_s, 10)
        raise invalid if parsed <= 0
        parsed
      end

    if row[:_destroy] == true
      raise invalid if id.nil?
      return { id:, _destroy: true }
    end

    if !row[:locale].is_a?(String) || !row[:translations].is_a?(ActionController::Parameters)
      raise invalid
    end

    { id:, locale: row[:locale], translations: row[:translations].to_unsafe_h }
  rescue ArgumentError
    raise invalid
  end

  def ensure_form_templates_enabled
    raise Discourse::InvalidAccess.new unless SiteSetting.enable_form_templates
  end
end
