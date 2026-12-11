# frozen_string_literal: true

class FormTemplatesController < ApplicationController
  include FormTemplateSubmissions

  requires_login
  before_action :ensure_form_templates_enabled

  def index
    form_templates = templates_for_display.order(:id)
    render_serialized(form_templates, FormTemplateSerializer, root: "form_templates")
  end

  def show
    params.require(:id)

    template = templates_for_display.find_by(id: params[:id])

    raise Discourse::NotFound if template.nil?

    template.process!(guardian)

    render_serialized(template, FormTemplateSerializer, root: "form_template", include_fields: true)
  end

  def render_output
    render_form_submission(
      category_id: params[:category_id],
      allow_incomplete_answers: true,
    ) { |raw| render json: { raw: } }
  end

  private

  def templates_for_display
    templates = accessible_form_templates
    SiteSetting.content_localization_enabled ? templates.includes(:localizations) : templates
  end

  def accessible_form_templates
    unassigned = FormTemplate.where.not(id: CategoryFormTemplate.select(:form_template_id))
    accessible =
      FormTemplate.where(
        id:
          CategoryFormTemplate.where(category_id: Category.secured(guardian)).select(
            :form_template_id,
          ),
      )
    unassigned.or(accessible)
  end

  def ensure_form_templates_enabled
    raise Discourse::InvalidAccess.new unless SiteSetting.enable_form_templates
  end
end
