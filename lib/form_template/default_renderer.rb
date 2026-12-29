# frozen_string_literal: true

class FormTemplate::DefaultRenderer
  CHOICE_TYPES = %w[dropdown multi-select]

  # `translations` is the overlay for the reporter's language, so the post uses
  # the wording shown on the form. Untranslated items keep the original text.
  def self.render(field_values, translations: nil)
    translations ||= {}

    field_values
      .fields
      .filter_map do |field|
        value = field_values.answers[field["id"]]
        next if value.blank? && value != true

        copy = translations[field["id"]] || {}
        choices = CHOICE_TYPES.include?(field["type"]) ? copy["choices"] || {} : {}

        text =
          case value
          when true
            "on"
          when Array
            value.map { |choice| choices[choice] || choice }.join("\n")
          else
            choices[value] || value
          end

        label = copy["label"] || field.dig("attributes", "label") || field["id"]
        "### #{label}\n#{text}"
      end
      .join("\n\n")
  end
end
