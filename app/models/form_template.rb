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

  class NotAllowed < StandardError
  end

  def save_with_localizations!(attributes, changes)
    transaction do
      lock! if persisted?
      assign_attributes(attributes)
      save!

      apply_localization_changes!(changes) if changes.present?
      validate_source_locale_change! if saved_change_to_locale?
    end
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

  def field_translations(fields: parsed_fields)
    return if !ContentLocalization.show_translated_form_template?(self)

    get_localization(fallback: false)&.translations_for(fields).presence
  end

  private

  def apply_localization_changes!(changes)
    existing = localizations.index_by(&:id)
    removals, upserts = changes.partition { |change| change[:_destroy] }
    removals.each { |change| existing.fetch(change[:id]) { raise Discourse::NotFound }.destroy! }

    target_locales = upserts.filter_map { |change| change[:locale] }.to_set
    upserts.each do |change|
      next if !change[:id]

      localization = existing.fetch(change[:id]) { raise Discourse::NotFound }
      if localization.locale != change[:locale] && target_locales.include?(localization.locale)
        localization.update_columns(locale: "~#{localization.id.to_s(36)}")
      end
    end

    upserts.each do |change|
      localization =
        if change[:id]
          existing.fetch(change[:id]) { raise Discourse::NotFound }
        else
          localizations.build
        end
      localization.update!(change.slice(:locale, :translations))
    end
  end

  def validate_source_locale_change!
    targets = localizations.reorder(nil).pluck(:locale)
    error =
      if locale.nil? && targets.present?
        "source_locale_required_with_translations"
      elsif locale.present? && targets.any? { |target| LocaleNormalizer.is_same?(locale, target) }
        "source_locale_has_translation"
      end
    return if !error

    errors.add(:locale, I18n.t("form_templates.errors.#{error}"))
    raise ActiveRecord::RecordInvalid.new(self)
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
