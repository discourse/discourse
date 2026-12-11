# frozen_string_literal: true

class FormTemplateTranslations
  class Stale < StandardError
  end

  TEXT_ATTRIBUTES = %w[label description placeholder none_label].freeze
  CHOICE_TYPES = %w[dropdown multi-select].freeze

  def initialize(form_template)
    @form_template = form_template
  end

  def slots
    @slots ||=
      begin
        result = { "name" => { kind: "name", source: @form_template.name } }
        translation_fields.each do |field|
          field_id = field.fetch("id").to_s
          type = field.fetch("type")
          TEXT_ATTRIBUTES.each do |attribute|
            source = field.dig("attributes", attribute)
            next unless source.is_a?(String) && source.present?

            key = slot_key(field_id, attribute)
            result[key] = { kind: attribute, field_id:, source: }
          end
          next if !CHOICE_TYPES.include?(type) || field["tag_group"].present?

          Array(field["choices"]).each do |choice|
            next unless choice.is_a?(String) && choice.present?

            key = slot_key(field_id, "choice", choice)
            result[key] = { kind: "choice", field_id:, source: choice }
          end
        end
        result
      end
  end

  def source_fingerprint(slot)
    Digest::SHA256.hexdigest(JSON.generate([@form_template.locale, slot.fetch(:source)]))
  end

  def editor_entries(localization)
    entries = localization&.entries || {}
    slots.map do |key, slot|
      saved = entries[key]
      slot.merge(
        key:,
        translation: saved&.fetch("text", nil),
        needs_review:
          saved&.fetch("text", nil).present? && saved["source"] != source_fingerprint(slot),
        version: entry_version(saved),
      )
    end
  end

  def display_entries(localization)
    return [] if localization.blank?

    editor_entries(localization).filter_map do |entry|
      next if entry[:kind] == "name" || entry[:needs_review] || entry[:translation].blank?

      entry.except(:key, :needs_review, :version)
    end
  end

  def translated_name(localization)
    entry = localization&.entries&.fetch("name", nil)
    if entry && entry["source"] == source_fingerprint({ source: @form_template.name })
      entry["text"].presence
    end
  end

  def revision
    Digest::SHA256.hexdigest(JSON.generate([@form_template.locale, slots]))
  end

  def render_output(serialized_answers)
    answers = JSON.parse(serialized_answers)
    raise Discourse::InvalidParameters.new(:answers) if !answers.is_a?(Hash)

    fields = source_fields
    if !fields.is_a?(Array) || translation_fields(fields).size != fields.size
      raise Discourse::InvalidParameters.new(
              I18n.t("form_templates.errors.invalid_translation_source"),
            )
    end

    values = FormTemplate::FieldValues.new(fields: @form_template.fields, answers:)
    raise Discourse::InvalidParameters.new(:answers) if !values.well_formed?

    FormTemplate::OutputRenderer.render(values, @form_template.output_template)
  rescue JSON::ParserError
    raise Discourse::InvalidParameters.new(:answers)
  end

  def save_manual!(locale:, revision:, changes:)
    @form_template.with_lock do
      @slots = nil
      if @form_template.locale.blank? || !LocaleSiteSetting.supported_locales.include?(locale) ||
           LocaleNormalizer.is_same?(@form_template.locale, locale)
        raise Discourse::InvalidParameters.new(:locale)
      end

      localization = @form_template.localizations.find_or_initialize_by(locale:)
      raise Stale if revision != self.revision

      entries = localization.entries.dup
      changes.each do |change|
        key, text, version = change.values_at(:key, :text, :version)
        slot = slots[key]
        raise Discourse::InvalidParameters.new(:changes) if slot.blank? || !text.is_a?(String)
        if entries[key]&.fetch("origin") == "manual" && version != entry_version(entries[key])
          raise Stale
        end

        if text.blank?
          if entries.key?(key)
            entries[key] = {
              "text" => "",
              "source" => source_fingerprint(slot),
              "origin" => "manual",
            }
          end
        else
          validate_text!(slot, text)
          entries[key] = {
            "text" => text,
            "source" => source_fingerprint(slot),
            "origin" => "manual",
          }
        end
      end

      limit =
        SiteSetting.max_form_template_content_length + SiteSetting.max_form_template_title_length
      if current_translation_length(entries) > limit
        raise Discourse::InvalidParameters.new(
                I18n.t("form_templates.errors.translations_too_long", count: limit),
              )
      end

      localization.update!(entries:)
      localization
    end
  end

  def validate_text!(slot, text)
    limit =
      if slot[:kind] == "name"
        SiteSetting.max_form_template_title_length
      else
        SiteSetting.max_form_template_content_length
      end
    if text.length > limit
      raise Discourse::InvalidParameters.new(
              I18n.t("form_templates.errors.translation_too_long", count: limit),
            )
    end
    raise Discourse::InvalidParameters.new(:text) if text.include?("\u0000")
    if slot[:kind] == "description" && !FormTemplateYamlValidator.safe_description?(text)
      raise Discourse::InvalidParameters.new(I18n.t("form_templates.errors.unsafe_translation"))
    end
  end

  def status(localization)
    entries = editor_entries(localization)
    return "needs_review" if entries.any? { |entry| entry[:needs_review] }
    return "missing" if entries.any? { |entry| entry[:translation].blank? }

    "complete"
  end

  def remaining_automatic_capacity(entries)
    [translation_length_limit - current_translation_length(entries), 0].max
  end

  def merge_automatic_entries(entries, updates)
    merged = entries.dup
    length = current_translation_length(entries)
    limit = translation_length_limit
    updates
      .sort_by do |key, entry|
        entry.fetch("text").length - entries[key]&.fetch("text")&.length.to_i
      end
      .each do |key, entry|
        previous_length = merged[key]&.fetch("text")&.length.to_i
        new_length = length - previous_length + entry.fetch("text").length
        next if new_length > limit && new_length > length

        merged[key] = entry
        length = new_length
      end
    merged
  end

  private

  def translation_length_limit
    SiteSetting.max_form_template_content_length + SiteSetting.max_form_template_title_length
  end

  def current_translation_length(entries)
    entries.slice(*slots.keys).values.sum { |entry| entry.fetch("text").length }
  end

  def source_fields
    YAML.safe_load(@form_template.template)
  rescue Psych::Exception
    nil
  end

  def translation_fields(fields = source_fields)
    return [] if !fields.is_a?(Array)

    fields = fields.select { |field| field.is_a?(Hash) && field["id"].present? }
    id_counts = fields.map { |field| field["id"].to_s }.tally
    fields.select do |field|
      id_counts[field["id"].to_s] == 1 &&
        FormTemplateYamlValidator::ALLOWED_TYPES.include?(field["type"]) &&
        (field["attributes"].nil? || field["attributes"].is_a?(Hash))
    end
  end

  def entry_version(entry)
    Digest::SHA256.hexdigest(JSON.generate(entry.sort)) if entry
  end

  def slot_key(*parts)
    Digest::SHA256.hexdigest(JSON.generate(parts))
  end
end
