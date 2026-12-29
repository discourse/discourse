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

    template = FormTemplate.create!(template_params)
    render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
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
    template.assign_attributes(template_params)

    if template.template_changed? && !params[:confirm_translation_removal] && template.valid?
      removals = template.translation_removals
      return render json: { translation_removals: removals }, status: :conflict if removals.present?
    end

    template.save!
    render_serialized(template, AdminFormTemplateSerializer, root: "form_template")
  end

  def destroy
    template = FormTemplate.find(params[:id])
    template.destroy!

    render json: success_json
  end

  private

  def template_params
    params.permit(:name, :template, :output_template)
  end

  def ensure_form_templates_enabled
    raise Discourse::InvalidAccess.new unless SiteSetting.enable_form_templates
  end
end
