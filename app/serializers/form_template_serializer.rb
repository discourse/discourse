# frozen_string_literal: true

class FormTemplateSerializer < ApplicationSerializer
  attributes :id, :name, :template, :translated_fields

  def name
    translations.translated_name(localization) || object.name
  end

  def translated_fields
    translations.display_entries(localization)
  end

  def include_translated_fields?
    @options[:include_fields] && localization.present?
  end

  private

  def translations
    @translations ||= FormTemplateTranslations.new(object)
  end

  def localization
    return if @options[:localize] == false
    return unless ContentLocalization.show_translated_form_template?(object)

    @localization ||= object.get_localization(fallback: false)
  end
end
