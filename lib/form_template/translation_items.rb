# frozen_string_literal: true

# The texts of a form template that an admin can translate, in display order.
class FormTemplate::TranslationItems
  include Enumerable

  Item =
    Data.define(:field_id, :attribute, :choice, :source, :field_label) do
      def name?
        attribute == "name"
      end

      def choice?
        attribute == "choice"
      end

      def as_json(*)
        { field_id:, attribute:, choice:, source:, field_label: }
      end
    end

  ATTRIBUTE_TYPES = {
    "label" => nil,
    "description" => nil,
    "placeholder" => %w[input textarea composer],
    "none_label" => %w[dropdown multi-select tag-chooser],
  }.freeze
  CHOICE_TYPES = %w[dropdown multi-select].freeze

  # Keys must match the strings the browser submits for YAML ids and choices.
  def self.key_for(value)
    case value
    when Float, Integer
      browser_number_key(value.to_f)
    when String
      value if value.present? && !value.include?("\0")
    when TrueClass, FalseClass
      value.to_s
    end
  end

  # JavaScript uses decimal notation for magnitudes in [1e-6, 1e21).
  def self.browser_number_key(number)
    return if !number.finite?
    return "0" if number.zero?

    if number.abs >= 1e-6 && number.abs < 1e21
      BigDecimal(number.to_s).to_s("F").delete_suffix(".0")
    else
      mantissa, exponent = number.to_s.split("e")
      "#{mantissa.delete_suffix(".0")}e#{exponent.sub("-0", "-")}"
    end
  end

  def initialize(form_template = nil, fields: form_template&.parsed_fields)
    @items = build(form_template&.name, fields)
    @index = @items.index_by { |item| [item.field_id, item.attribute, item.choice] }
  end

  # Choices whose value changed in place, such as a typo fix, keyed by
  # [field_id, new choice]. Only fields that keep their number of choices count,
  # so added, removed, or reordered choices are not paired.
  def choice_renames(previous)
    previous_choices = previous.choices_by_field
    choices_by_field.each_with_object({}) do |(field_id, choices), renames|
      before = previous_choices[field_id]
      next if before&.size != choices.size

      before
        .zip(choices)
        .each do |old, new|
          next if old == new || choices.include?(old) || before.include?(new)
          renames[[field_id, new]] = old
        end
    end
  end

  def each(&)
    @items.each(&)
  end

  def find(field_id:, attribute:, choice: nil)
    @index[[field_id, attribute, choice]]
  end

  protected

  def choices_by_field
    @items.select(&:choice?).group_by(&:field_id).transform_values { |items| items.map(&:choice) }
  end

  private

  def build(name, fields)
    items = [
      Item.new(field_id: nil, attribute: "name", choice: nil, source: name, field_label: nil),
    ]
    return items if !fields.is_a?(Array)

    seen = Set.new
    fields.each do |field|
      next if !field.is_a?(Hash)

      id = self.class.key_for(field["id"])
      next if id.nil? || !seen.add?(id)

      attributes = field["attributes"].is_a?(Hash) ? field["attributes"] : {}
      field_label = text(attributes["label"]) || id

      ATTRIBUTE_TYPES.each do |attribute, types|
        next if types && !types.include?(field["type"])

        source = text(attributes[attribute])
        items << Item.new(field_id: id, attribute:, choice: nil, source:, field_label:) if source
      end

      next if !CHOICE_TYPES.include?(field["type"]) || field["tag_group"].present?
      next if !field["choices"].is_a?(Array)

      field["choices"]
        .filter_map { |value| self.class.key_for(value) }
        .uniq
        .each do |choice|
          items << Item.new(
            field_id: id,
            attribute: "choice",
            choice:,
            source: choice,
            field_label:,
          )
        end
    end

    items
  end

  def text(value)
    value if value.is_a?(String) && value.present?
  end
end
