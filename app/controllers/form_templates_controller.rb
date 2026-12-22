# frozen_string_literal: true

class FormTemplatesController < ApplicationController
  include FormTemplateSubmissions

  requires_login
  before_action :ensure_form_templates_enabled

  def index
    form_templates = with_localizations(accessible_form_templates.order(:id))
    render_serialized(
      form_templates,
      FormTemplateSerializer,
      root: "form_templates",
      localize: true,
    )
  end

  def show
    params.require(:id)

    template = with_localizations(accessible_form_templates).find_by(id: params[:id])
    raise Discourse::NotFound if template.nil?

    field_translations = template.field_translations
    template.process!(guardian)

    render_serialized(
      template,
      FormTemplateSerializer,
      root: "form_template",
      field_translations:,
      localize: true,
    )
  end

  def render_output
    render_form_submission(
      category_id: params[:category_id],
      allow_incomplete_answers: true,
    ) { |raw| render json: { raw: } }
  end

  private

  def with_localizations(templates)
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
