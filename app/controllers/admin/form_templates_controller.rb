# frozen_string_literal: true

class Admin::FormTemplatesController < Admin::StaffController
  before_action :ensure_form_templates_enabled

  def index
    form_templates = FormTemplate.all.order(:id)
    render_serialized(form_templates, AdminFormTemplateSerializer, root: "form_templates")
  end

  def new
  end

  def preview
    params.require(:name)
    params.require(:template)

    if params[:id].present?
      template = FormTemplate.find(params[:id])
      template.assign_attributes(template_params)
    else
      template = FormTemplate.new(template_params)
    end

    begin
      template.validate!
      template.process!(guardian)
      render_serialized(template, FormTemplateSerializer, root: "form_template", localize: false)
    rescue FormTemplate::NotAllowed => err
      render_json_error(err.message)
    end
  end

  def create
    params.require(:name)
    params.require(:template)

    begin
      template = FormTemplate.create!(template_params)
      render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
    rescue FormTemplate::NotAllowed => err
      render_json_error(err.message)
    end
  end

  def show
    template = FormTemplate.find(params[:id])
    render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
  end

  def edit
    FormTemplate.find(params[:id])
  end

  def update
    template = FormTemplate.find(params[:id])

    begin
      template.update!(template_params)
      render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
    rescue FormTemplate::NotAllowed => err
      render_json_error(err.message)
    end
  end

  def destroy
    template = FormTemplate.find(params[:id])
    template.destroy!

    render json: success_json
  end

  private

  def template_params
    permitted = params.permit(:name, :template, :output_template)
    if guardian.can_localize_form_templates? && params.key?(:locale)
      locale = params[:locale]
      raise Discourse::InvalidParameters.new(:locale) unless locale.nil? || locale.is_a?(String)

      permitted[:locale] = locale
    end
    permitted
  end

  def ensure_form_templates_enabled
    raise Discourse::InvalidAccess.new unless SiteSetting.enable_form_templates
  end
end
