# frozen_string_literal: true

class FormTemplate < ActiveRecord::Base
  include Localizable

  normalizes :locale, with: ->(value) { value.presence&.tr("-", "_") }
  validates :locale, length: { maximum: 20 }, allow_nil: true
  validate :validate_locale

  validates :name,
            presence: true,
            uniqueness: true,
            length: {
              maximum: -> { SiteSetting.max_form_template_title_length },
            }
  validates :template,
            presence: true,
            length: {
              maximum: -> { SiteSetting.max_form_template_content_length },
            }
  validates_with FormTemplateYamlValidator, if: ->(ft) { ft.template }

  validates :output_template,
            length: {
              maximum: -> { SiteSetting.max_form_template_content_length },
            },
            allow_nil: true
  validate :validate_output_template

  has_many :category_form_templates, dependent: :destroy
  has_many :categories, through: :category_form_templates

  after_update :prune_removed_translation_entries, if: :saved_change_to_template?
  after_save_commit :notify_translation_source_changed

  class NotAllowed < StandardError
  end

  def fields
    YAML
      .safe_load(template)
      .each { |field| field.delete("validations") unless field["validations"].is_a?(Hash) }
  end

  def process!(guardian)
    parsed_template = YAML.safe_load(template)

    tag_group_names = parsed_template.map { |f| f["tag_group"] }.compact.map(&:downcase).uniq

    tag_groups =
      TagGroup
        .includes(:base_tags)
        .visible(guardian)
        .where("lower(name) IN (?)", tag_group_names)
        .index_by { |tg| tg.name }

    parsed_template.map! do |form_field|
      next form_field unless form_field["tag_group"]

      tag_group_name = form_field["tag_group"]
      tags = tag_groups[tag_group_name].base_tags
      ordered_field = {}

      tags =
        tags.sort_by do |t|
          # Transform the name to the displayed value before ordering
          display = t.description.presence || t.name.tr("-", " ").upcase
          display
        end

      form_field.each do |key, value|
        ordered_field[key] = value

        ordered_field["choices"] = tags.map { |t| { "id" => t.id, "name" => t.name } } if key ==
          "id"
      end

      ordered_field["attributes"] ||= {}
      ordered_field["attributes"]["tag_group"] = tag_group_name
      translated_tags = tags.select { |t| t.description }.to_h { |t| [t.name, t.description] }
      ordered_field["attributes"]["tag_choices"] = translated_tags

      ordered_field
    end

    self.template = YAML.dump(parsed_template)
    self
  end

  private

  def validate_locale
    if locale.present? && !LocaleSiteSetting.supported_locales.include?(locale)
      errors.add(:locale, :invalid)
    end
  end

  def prune_removed_translation_entries
    return if !localizations.exists?

    keys = FormTemplateTranslations.new(self).slots.keys
    localizations.find_each do |localization|
      entries = localization.entries.slice(*keys)
      localization.update!(entries:) if entries != localization.entries
    end
  end

  def notify_translation_source_changed
    return if !SiteSetting.content_localization_enabled || locale.blank?

    if saved_change_to_template? || saved_change_to_name? || saved_change_to_locale?
      DiscourseEvent.trigger(:form_template_translation_source_changed, id)
    end
  end

  def validate_output_template
    FormTemplate::OutputRenderer.parse(output_template) if output_template.present?
  rescue Liquid::Error => e
    errors.add(
      :output_template,
      I18n.t("form_templates.errors.invalid_output_template", error: e.message),
    )
  end
end

# == Schema Information
#
# Table name: form_templates
#
#  id              :bigint           not null, primary key
#  name            :string           not null
#  output_template :text
#  template        :text             not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  locale          :string(20)
#
# Indexes
#
#  index_form_templates_on_name  (name) UNIQUE
#
