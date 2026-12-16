# frozen_string_literal: true

# Saves the source language of a form template and the changed texts of one
# translation. A blank text removes the translation, so the source text shows.
class FormTemplate::TranslationSaver
  # The admin translated a text the template no longer has.
  class Outdated < StandardError
  end

  def self.call(**)
    new(**).call
  end

  def initialize(form_template:, locale:, source_locale:, changes:)
    @form_template = form_template
    @locale = locale
    @source_locale = source_locale
    @changes = changes
  end

  def call
    @form_template.transaction do
      @form_template.lock!
      update_source_locale!

      items = FormTemplate::TranslationItems.new(@form_template)
      localization = @form_template.localizations.find_or_initialize_by(locale: @locale)
      @changes.each { |change| apply(localization, items, change) }
      localization.prune(items)

      if localization.empty?
        localization.destroy! if localization.persisted?
        nil
      else
        localization.save!
        localization
      end
    end
  end

  private

  def update_source_locale!
    return if @source_locale.blank? || @source_locale == @form_template.locale

    if @form_template.localizations.any? { |l| LocaleNormalizer.is_same?(l.locale, @source_locale) }
      raise Discourse::InvalidParameters.new(
              I18n.t("form_templates.errors.source_locale_has_translation"),
            )
    end

    @form_template.update!(locale: @source_locale)
  end

  def apply(localization, items, change)
    item =
      items.find(
        field_id: change[:field_id].presence,
        attribute: change[:attribute],
        choice: change[:choice].presence,
      )
    raise Outdated if !item

    text = change[:text]
    source = change[:source]
    raise Discourse::InvalidParameters.new(:changes) if !text.is_a?(String) || !source.is_a?(String)

    if text.blank?
      localization.remove(item)
    else
      validate!(item, text, source)
      localization.store(item, text: text.strip, source:)
    end
  end

  def validate!(item, text, source)
    max_length =
      if item.name?
        SiteSetting.max_form_template_title_length
      else
        FormTemplateLocalization.max_text_length
      end
    error =
      if text.length > max_length || source.length > FormTemplateLocalization.max_text_length
        I18n.t("form_templates.errors.translation_too_long", source: label(item), count: max_length)
      elsif text.include?("\0")
        I18n.t("form_templates.errors.invalid_translation")
      elsif item.attribute == "description" && !FormTemplateYamlValidator.safe_html?(text)
        I18n.t("form_templates.errors.unsafe_translation", source: label(item))
      end

    raise Discourse::InvalidParameters.new(error) if error
  end

  def label(item)
    item.source.truncate(40)
  end
end
