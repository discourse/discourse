# frozen_string_literal: true

class FormTemplateTranslationsSerializer < ApplicationSerializer
  attributes :id, :name, :locale, :items, :localizations

  def items
    translation_items.as_json
  end

  def localizations
    object.localizations.map do |localization|
      { locale: localization.locale, entries: localization.editor_entries(translation_items) }
    end
  end

  private

  def translation_items
    @translation_items ||= FormTemplate::TranslationItems.new(object)
  end
end
