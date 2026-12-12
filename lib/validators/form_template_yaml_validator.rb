# frozen_string_literal: true

class FormTemplateYamlValidator < ActiveModel::Validator
  RESERVED_KEYWORDS = %w[title body category category_id tags]
  ALLOWED_TYPES = %w[checkbox dropdown input multi-select textarea upload tag-chooser composer]
  HTML_SANITIZATION_OPTIONS = {
    elements: ["a"],
    attributes: {
      "a" => %w[href target],
    },
    protocols: {
      "a" => {
        "href" => %w[http https mailto],
      },
    },
  }

  def self.safe_html?(description)
    Sanitize.fragment(description, HTML_SANITIZATION_OPTIONS) ==
      Loofah.html5_fragment(description).to_s
  end

  def validate(record)
    yaml = Psych.safe_load(record.template)

    unless yaml.is_a?(Array)
      record.errors.add(:template, I18n.t("form_templates.errors.invalid_yaml"))
      return
    end

    existing_ids = []
    tag_group_names = []
    yaml.each do |field|
      if !field.is_a?(Hash)
        record.errors.add(:template, I18n.t("form_templates.errors.invalid_field"))
        next
      end
      check_field_options(record, field)
      check_missing_fields(record, field)
      check_allowed_types(record, field)
      check_ids(record, field, existing_ids)
      check_descriptions_html(record, field)
      tag_group = field["tag_group"]
      if tag_group.is_a?(String)
        tag_group_names << tag_group
      elsif !tag_group.nil?
        record.errors.add(:template, I18n.t("form_templates.errors.invalid_yaml"))
      end
    end

    check_tag_groups(record, tag_group_names)
  rescue Psych::Exception
    record.errors.add(:template, I18n.t("form_templates.errors.invalid_yaml"))
  end

  def check_field_options(record, field)
    return if %w[attributes validations].all? { |key| field[key].nil? || field[key].is_a?(Hash) }
    record.errors.add(:template, I18n.t("form_templates.errors.invalid_field_options"))
  end

  def check_allowed_types(record, field)
    if !ALLOWED_TYPES.include?(field["type"])
      record.errors.add(
        :template,
        I18n.t(
          "form_templates.errors.invalid_type",
          type: field["type"],
          valid_types: ALLOWED_TYPES.join(", "),
        ),
      )
    end
  end

  def check_missing_fields(record, field)
    if field["type"].blank?
      record.errors.add(:template, I18n.t("form_templates.errors.missing_type"))
    end
    record.errors.add(:template, I18n.t("form_templates.errors.missing_id")) if field["id"].blank?
  end

  def check_descriptions_html(record, field)
    return if !field["attributes"].is_a?(Hash)
    description = field.dig("attributes", "description")

    return if description.nil?
    if !description.is_a?(String)
      record.errors.add(:template, I18n.t("form_templates.errors.invalid_yaml"))
      return
    end
    return if description.blank?

    unless self.class.safe_html?(description)
      record.errors.add(:template, I18n.t("form_templates.errors.unsafe_description"))
    end
  end

  def check_ids(record, field, existing_ids)
    if RESERVED_KEYWORDS.include?(field["id"])
      record.errors.add(:template, I18n.t("form_templates.errors.reserved_id", id: field["id"]))
    end

    # Answers are keyed by the id as a string, so `1` and `'1'` collide.
    if existing_ids.include?(field["id"].to_s)
      record.errors.add(:template, I18n.t("form_templates.errors.duplicate_ids"))
    end

    existing_ids << field["id"].to_s if field["id"].present?
  end

  def check_tag_groups(record, tag_group_names)
    tag_group_names = tag_group_names.compact.map(&:downcase).uniq
    return if tag_group_names.empty?

    valid_tag_group_names =
      TagGroup.where("lower(name) IN (?)", tag_group_names).pluck(:name).map(&:downcase)
    invalid_tag_groups = tag_group_names - valid_tag_group_names
    invalid_tag_groups.each do |tag_group_name|
      record.errors.add(
        :template,
        I18n.t("form_templates.errors.invalid_tag_group", tag_group_name: tag_group_name),
      )
    end
  end
end
