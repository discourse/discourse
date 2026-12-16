# frozen_string_literal: true

class Admin::FormTemplatesController < Admin::AdminController
  before_action :ensure_form_templates_enabled

  def index
    render_serialized(FormTemplate.order(:id), AdminFormTemplateSerializer, root: "form_templates")
  end

  def new
  end

  def preview
    if params[:id].present? && !params.key?(:name) && !params.key?(:template) &&
         !params.key?(:output_template)
      template = FormTemplate.find(params[:id])
    else
      template = params[:id].present? ? FormTemplate.find(params[:id]) : FormTemplate.new
      template.assign_attributes(required_source_params)
      template.validate! if template.new_record? || template.changed?
    end

    render_serialized(
      template,
      FormTemplateSerializer,
      root: "form_template",
      processed_template: template.processed_template(guardian),
    )
  end

  def create
    template = FormTemplate.new
    template.save_with_localizations!(
      required_source_params.merge(locale_params),
      localization_changes,
    )
    render_serialized(template, AdminFormTemplateSerializer, root: "form_template", status: 201)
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
    template.save_with_localizations!(source_params.merge(locale_params), localization_changes)
    render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
  end

  def destroy
    template = FormTemplate.find(params[:id])
    template.with_lock { template.destroy! }

    render json: success_json
  end

  private

  def source_params
    %i[name template].each do |key|
      raise Discourse::InvalidParameters.new(key) if params.key?(key) && !params[key].is_a?(String)
    end
    if params.key?(:output_template) && !params[:output_template].nil? &&
         !params[:output_template].is_a?(String)
      raise Discourse::InvalidParameters.new(:output_template)
    end
    params.permit(:name, :template, :output_template).to_h
  end

  def required_source_params
    params.require(:name)
    params.require(:template)
    source_params
  end

  def locale_params
    return {} if !SiteSetting.content_localization_enabled || !params.key?(:locale)

    locale = params[:locale]
    raise Discourse::InvalidParameters.new(:locale) if !locale.nil? && !locale.is_a?(String)
    { locale: }
  end

  def localization_changes
    return [] if !SiteSetting.content_localization_enabled || !params.key?(:localizations)

    rows = params[:localizations]
    if !rows.is_a?(Array) || null_localization_rows?
      raise Discourse::InvalidParameters.new(:localizations)
    end

    changes = rows.map { |row| localization_change(row) }
    ids = changes.pluck(:id).compact
    locales = changes.pluck(:locale).compact
    if ids.uniq != ids || locales.uniq != locales
      raise Discourse::InvalidParameters.new(:localizations)
    end

    changes
  end

  def null_localization_rows?
    return false if request.content_mime_type != Mime[:json]

    # Rails removes null array entries before exposing them in params.
    body = JSON.parse(request.raw_post)
    rows = body["localizations"] if body.is_a?(Hash)
    rows.is_a?(Array) && rows.include?(nil)
  end

  def localization_change(row)
    invalid = Discourse::InvalidParameters.new(:localizations)
    raise invalid if !row.is_a?(ActionController::Parameters)

    id =
      if row.key?(:id)
        value = row[:id]
        raise invalid unless value.is_a?(Integer) || value.is_a?(String)
        raise invalid unless value.to_s.match?(/\A[1-9][0-9]{0,18}\z/)
        value.to_i
      end

    if row[:_destroy] == true
      raise invalid if !id || (row.keys - %w[id _destroy]).present?
      return { id:, _destroy: true }
    end

    if (row.keys - %w[id locale translations]).present? || !row[:locale].is_a?(String) ||
         !row[:translations].is_a?(ActionController::Parameters)
      raise invalid
    end

    { id:, locale: row[:locale], translations: row[:translations].to_unsafe_h }
  end

  def ensure_form_templates_enabled
    raise Discourse::InvalidAccess.new unless SiteSetting.enable_form_templates
  end
end
