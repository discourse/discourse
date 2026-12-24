# frozen_string_literal: true

# Stores one language of a form template. Each translated text keeps the
# source text it was translated from, so a later source edit can be detected:
#
#   {
#     "name" => { "text" => "Rapport de bug", "source" => "Bug report" },
#     "fields" => {
#       "platform" => {
#         "label" => { "text" => "Plateforme", "source" => "Platform" },
#         "choices" => { "PC" => { "text" => "Ordinateur", "source" => "PC" } },
#       },
#     },
#   }
class FormTemplateLocalization < ActiveRecord::Base
  include LocaleMatchable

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

  def self.max_text_length
    SiteSetting.max_form_template_content_length
  end

  def entry(item)
    entry = translations.dig(*path(item)) if translations.is_a?(Hash)
    entry if entry.is_a?(Hash)
  end

  def current_text(item)
    entry = entry(item)
    entry["text"] if entry && entry["source"] == item.source
  end

  def store(item, text:, source:)
    *parents, key = path(item)
    updated = translations.is_a?(Hash) ? translations.deep_dup : {}
    parents.inject(updated) { |node, part| node[part] ||= {} }[key] = {
      "text" => text,
      "source" => source,
    }
    self.translations = updated
  end

  def remove(item)
    *parents, key = path(item)
    updated = translations.is_a?(Hash) ? translations.deep_dup : {}
    parent = parents.inject(updated) { |node, part| node[part] if node.is_a?(Hash) }
    parent.delete(key) if parent.is_a?(Hash)
    self.translations = updated
  end

  # Keeps only entries for texts the source template still has. A renamed choice
  # keeps its entry with the old source, so the editor asks for a review.
  def prune(items, renames = {})
    kept =
      items.filter_map do |item|
        previous = renames[[item.field_id, item.choice]] if item.choice?
        entry = entry(item) || (entry(item.with(choice: previous)) if previous)
        [item, entry] if entry
      end
    self.translations = {}
    kept.each { |item, entry| store(item, text: entry["text"], source: entry["source"]) }
  end

  def entry_count
    entries.size
  end

  def empty?
    translations.blank? || (translations["name"].blank? && translations["fields"].blank?)
  end

  def editor_entries(items)
    items.filter_map do |item|
      entry = entry(item)
      next if !entry

      item
        .as_json
        .slice(:field_id, :attribute, :choice)
        .merge(text: entry["text"], source: entry["source"])
    end
  end

  # Composer overlay keyed by field id. Texts whose source changed are left out.
  def overlay(items)
    items.each_with_object({}) do |item, overlay|
      next if item.name?

      text = current_text(item)
      next if text.nil?

      field = overlay[item.field_id] ||= {}
      if item.choice?
        (field["choices"] ||= {})[item.choice] = text
      else
        field[item.attribute] = text
      end
    end
  end

  def translated_name(name)
    entry = translations["name"] if translations.is_a?(Hash)
    entry["text"] if entry.is_a?(Hash) && entry["source"] == name
  end

  private

  def path(item)
    if item.name?
      ["name"]
    elsif item.choice?
      ["fields", item.field_id, "choices", item.choice]
    else
      ["fields", item.field_id, item.attribute]
    end
  end

  # [attribute, entry] pairs; a malformed node is returned as an invalid entry.
  def entries
    entries = []
    entries << ["name", translations["name"]] if translations.key?("name")
    fields = translations["fields"] || {}
    return entries << ["fields", fields] if !fields.is_a?(Hash)

    fields.each_value do |copy|
      next entries << ["field", copy] if !copy.is_a?(Hash)

      copy.each do |attribute, value|
        if attribute == "choices" && value.is_a?(Hash)
          value.each_value { |entry| entries << ["choice", entry] }
        else
          entries << [attribute, value]
        end
      end
    end
    entries
  end

  def valid_entry?(attribute, entry)
    return false if !entry.is_a?(Hash)

    text = entry["text"]
    text.is_a?(String) && text.present? && !text.include?("\0") && entry["source"].is_a?(String) &&
      (attribute != "description" || FormTemplateYamlValidator.safe_html?(text))
  end

  def validate_source_locale
    if !LocaleSiteSetting.supported_locales.include?(form_template&.locale)
      errors.add(:locale, I18n.t("form_templates.errors.source_locale_required"))
    elsif LocaleNormalizer.is_same?(locale, form_template.locale)
      errors.add(:locale, I18n.t("form_templates.errors.locale_same_as_source"))
    end
  end

  def validate_translations
    if !translations.is_a?(Hash) || empty?
      errors.add(:translations, I18n.t("form_templates.errors.invalid_translations"))
      return
    end

    if entries.any? { |attribute, entry| !valid_entry?(attribute, entry) }
      errors.add(:translations, I18n.t("form_templates.errors.invalid_translations"))
      return
    end

    if entries.sum { |_, entry| entry["text"].length } > self.class.max_text_length
      errors.add(
        :translations,
        I18n.t("form_templates.errors.translations_too_long", count: self.class.max_text_length),
      )
    end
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
