# frozen_string_literal: true

Fabricator(:form_template_localization) do
  form_template do
    Fabricate(
      :form_template,
      locale: "en",
      template: "- type: input\n  id: name\n  attributes:\n    label: Name\n",
    )
  end
  locale "fr"
  translations do |attrs|
    field =
      attrs[:form_template]&.parsed_fields&.find do |f|
        f.is_a?(Hash) && f["attributes"].is_a?(Hash)
      end
    key = FormTemplateLocalization::COPY_KEYS.find { |k| field&.dig("attributes", k).present? }
    if field && key
      { field["id"].to_s => { key => "Translated" } }
    else
      { "name" => { "label" => "Nom" } }
    end
  end
end
