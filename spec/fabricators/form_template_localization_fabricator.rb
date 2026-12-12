# frozen_string_literal: true

Fabricator(:form_template_localization) do
  form_template
  locale "fr"
  translations { {} }
end
