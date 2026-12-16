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
    parsed_fields.each do |field|
      field.delete("validations") unless field["validations"].is_a?(Hash)
    end
  end

  def parsed_fields
    return [] if template.blank?

    YAML.safe_load(template)
  end

  def processed_template(guardian, fields: parsed_fields)
    YAML.dump(fields_for(guardian, fields:))
  end

  def fields_for(guardian, fields: self.fields)
    tag_group_names =
      fields
        .filter_map { |field| field["tag_group"]&.downcase if field["type"] == "tag-chooser" }
        .uniq
    tag_groups =
      if tag_group_names.empty?
        {}
      else
        TagGroup
          .visible(guardian)
          .includes(:base_tags)
          .where_name(tag_group_names)
          .index_by { |group| group.name.downcase }
      end

    fields.map do |field|
      next field if field["type"] != "tag-chooser" || field["tag_group"].blank?

      group = tag_groups[field["tag_group"]&.downcase]
      tags =
        (group&.base_tags || []).sort_by do |tag|
          tag.description.presence || tag.name.tr("-", " ").upcase
        end
      attributes =
        (field["attributes"] || {}).merge(
          "tag_group" => group&.name,
          "tag_choices" =>
            tags.filter_map { |tag| [tag.name, tag.description] if tag.description }.to_h,
        )

      processed_field =
        field.merge(
          "choices" => tags.map { |tag| { "id" => tag.id, "name" => tag.name } },
          "attributes" => attributes,
        )
      # An unavailable group must not make the form impossible to submit.
      if !group && field["validations"].is_a?(Hash)
        processed_field["validations"] = field["validations"].except("required")
      end
      processed_field
    end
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
