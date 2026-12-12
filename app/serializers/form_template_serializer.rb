# frozen_string_literal: true

class FormTemplateSerializer < ApplicationSerializer
  attributes :id, :name, :template, :field_translations

  def template
    @options[:processed_template] || object.template
  end

  def field_translations
    @options[:field_translations]
  end

  def include_field_translations?
    field_translations.present?
  end
end
