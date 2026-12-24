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
  translations do
    { "fields" => { "name" => { "label" => { "text" => "Nom", "source" => "Name" } } } }
  end
end
