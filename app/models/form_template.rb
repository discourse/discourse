# frozen_string_literal: true

class FormTemplate < ActiveRecord::Base
  include Localizable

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

  # Keep normalized locale matches stable when more than one regional variant exists.
  has_many :localizations,
           -> { order(:locale) },
           class_name: "FormTemplateLocalization",
           dependent: :destroy,
           inverse_of: :form_template

  validates :locale,
            inclusion: {
              in: -> { LocaleSiteSetting.supported_locales },
            },
            length: {
              maximum: 20,
            },
            allow_nil: true

  after_update :prune_translations, if: :saved_change_to_template?

  class NotAllowed < StandardError
  end

  def fields
    YAML
      .safe_load(template)
      .each { |field| field.delete("validations") unless field["validations"].is_a?(Hash) }
  end

  def parsed_fields
    return [] if template.blank?

    YAML.safe_load(template)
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

  def field_translations
    user_localization&.overlay(FormTemplate::TranslationItems.new(self)).presence
  end

  def display_name
    user_localization&.translated_name(name) || name
  end

  # Counts, by locale, the saved translations the assigned template would remove.
  def translation_removals
    items = FormTemplate::TranslationItems.new(self)
    renames = items.choice_renames(translation_items_for(attribute_in_database(:template)))
    localizations.each_with_object({}) do |localization, removals|
      kept = localization.dup.tap { |copy| copy.prune(items, renames) }.entry_count
      count = localization.entry_count - kept
      removals[localization.locale] = count if count > 0
    end
  end

  private

  def user_localization
    return if !ContentLocalization.show_translated_form_template?(self)

    get_localization(fallback: false)
  end

  def prune_translations
    items = FormTemplate::TranslationItems.new(self)
    renames = items.choice_renames(translation_items_for(template_before_last_save))
    localizations.each do |localization|
      localization.prune(items, renames)
      localization.empty? ? localization.destroy! : localization.save!(validate: false)
    end
  end

  def translation_items_for(yaml)
    fields = YAML.safe_load(yaml) if yaml.present?
    FormTemplate::TranslationItems.new(fields:)
  rescue Psych::Exception
    FormTemplate::TranslationItems.new(fields: nil)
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
#  locale          :string(20)
#  name            :string           not null
#  output_template :text
#  template        :text             not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#
# Indexes
#
#  index_form_templates_on_name  (name) UNIQUE
#
