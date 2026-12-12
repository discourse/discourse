# frozen_string_literal: true

class FormTemplateLocalization < ActiveRecord::Base
  include LocaleMatchable

  COPY_KEYS = %w[label description]
  PLACEHOLDER_TYPES = %w[input textarea composer]
  CHOICE_TYPES = %w[dropdown multi-select]
  NONE_LABEL_TYPES = CHOICE_TYPES + %w[tag-chooser]

  belongs_to :form_template, inverse_of: :localizations

  validates :locale,
            presence: true,
            length: {
              maximum: 20,
            },
            inclusion: {
              in: -> { LocaleSiteSetting.supported_locales },
            },
            uniqueness: {
              scope: :form_template_id,
            }
  validate :validate_source_locale, :validate_translations

  def translations_for(fields)
    return {} if !translations.is_a?(Hash) || !fields.is_a?(Array)

    fields.each_with_object({}) do |field, overlay|
      next if !field.is_a?(Hash)

      id = field["id"].to_s
      next if id.include?("\0")

      copy = translations[id]
      next if !copy.is_a?(Hash)

      field_overlay = copy_for(field, copy)
      overlay[id] = field_overlay if field_overlay.present?
    end
  end

  private

  def copy_for(field, copy)
    type = field["type"]
    keys = COPY_KEYS.dup
    keys << "placeholder" if PLACEHOLDER_TYPES.include?(type)
    keys << "none_label" if NONE_LABEL_TYPES.include?(type)

    overlay =
      copy
        .slice(*keys)
        .select do |key, value|
          field["attributes"].is_a?(Hash) && field["attributes"][key].present? &&
            valid_text?(value) &&
            (key != "description" || FormTemplateYamlValidator.safe_html?(value))
        end

    if CHOICE_TYPES.include?(type) && field["tag_group"].blank? && field["choices"].is_a?(Array) &&
         copy["choices"].is_a?(Hash)
      choices = copy["choices"].slice(*field["choices"].filter_map { |choice| choice_key(choice) })
      choices.select! { |_, value| valid_text?(value) }
      overlay["choices"] = choices if choices.present?
    end

    overlay
  end

  def choice_key(choice)
    case choice
    when Float
      choice.finite? && choice == choice.to_i ? choice.to_i.to_s : choice.to_s
    when String
      choice if !choice.include?("\0")
    when Integer, TrueClass, FalseClass
      choice.to_s
    end
  end

  def valid_text?(value)
    value.is_a?(String) && value.present? && !value.include?("\0")
  end

  def validate_source_locale
    if !LocaleSiteSetting.supported_locales.include?(form_template&.locale)
      errors.add(:locale, I18n.t("form_templates.errors.source_locale_required"))
    elsif LocaleNormalizer.is_same?(locale, form_template.locale)
      errors.add(:locale, I18n.t("form_templates.errors.locale_same_as_source"))
    end
  end

  def validate_translations
    if !translations.is_a?(Hash)
      errors.add(:translations, I18n.t("form_templates.errors.invalid_translations"))
      return
    end

    max_length = SiteSetting.max_form_template_content_length
    if translations.to_json.length > max_length
      errors.add(:translations, :too_long, count: max_length)
      return
    end

    if translations != translations_for(form_template&.parsed_fields)
      errors.add(:translations, I18n.t("form_templates.errors.invalid_translations"))
    end
  rescue Psych::Exception
    errors.add(:translations, I18n.t("form_templates.errors.invalid_translations"))
  end
end

# == Schema Information
#
# Table name: form_template_localizations
#
#  id               :bigint           not null, primary key
#  locale           :string(20)       not null
#  translations     :jsonb            not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  form_template_id :bigint           not null
#
# Indexes
#
#  idx_on_form_template_id_locale_26f46e9b56  (form_template_id,locale) UNIQUE
#
