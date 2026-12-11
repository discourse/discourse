# frozen_string_literal: true

describe Admin::FormTemplateTranslationsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user) { Fabricate(:user, locale: "fr") }
  fab!(:form_template) { Fabricate(:form_template, locale: "en", template: <<~YAML) }
        - type: input
          id: steps
          attributes:
            label: Reproduction steps
            placeholder: Enter the steps
      YAML

  before do
    SiteSetting.content_localization_enabled = true
    SiteSetting.allowed_user_locales = "all"
  end

  it "falls back to the changed source until the author reviews the translation" do
    sign_in(admin)
    path = "/admin/customize/form-templates/#{form_template.id}/translations.json"
    get path, params: { locale: "fr" }
    expect(response.status).to eq(200)
    entry = response.parsed_body["entries"].find { |field| field["kind"] == "label" }

    put path,
        params: {
          locale: "fr",
          revision: response.parsed_body["revision"],
          changes: [{ key: entry["key"], text: "Étapes pour reproduire" }],
        },
        as: :json
    expect(response.status).to eq(200)

    sign_in(user)
    member_path = "/form-templates/#{form_template.id}.json"
    get member_path
    expect(response.status).to eq(200)
    template = response.parsed_body["form_template"]
    expect(template["translated_fields"]).to contain_exactly(
      {
        "kind" => "label",
        "field_id" => "steps",
        "source" => "Reproduction steps",
        "translation" => "Étapes pour reproduire",
      },
    )
    expect(template["template"]).to include("Enter the steps")

    form_template.update!(template: form_template.template.sub("Reproduction steps", "Steps"))

    get member_path
    expect(response.parsed_body["form_template"]["translated_fields"]).to eq([])

    sign_in(admin)
    get path, params: { locale: "fr" }
    entries = response.parsed_body["entries"]
    revised = entries.find { |field| field["kind"] == "label" }
    expect(revised["needs_review"]).to eq(true)
    put path,
        params: {
          locale: "fr",
          revision: response.parsed_body["revision"],
          changes: [
            { key: revised["key"], version: revised["version"], text: revised["translation"] },
          ],
        },
        as: :json
    expect(response.status).to eq(200)
    confirmed = response.parsed_body["entries"].find { |field| field["kind"] == "label" }
    expect(confirmed).to include("needs_review" => false, "translation" => "Étapes pour reproduire")

    put path,
        params: {
          locale: "fr",
          revision: response.parsed_body["revision"],
          changes: [{ key: confirmed["key"], version: confirmed["version"], text: "" }],
        },
        as: :json
    expect(response.status).to eq(200)

    form_template.update!(template: form_template.template.sub("Steps", "Steps to reproduce"))
    get path, params: { locale: "fr" }
    cleared = response.parsed_body["entries"].find { |field| field["kind"] == "label" }
    expect(cleared).to include("needs_review" => false, "translation" => "")
    expect(response.parsed_body["locales"]["fr"]).to eq("missing")
  end

  it "previews the saved output template with sample answers" do
    sign_in(admin)
    form_template.update!(output_template: "## Report\n{{ answers.steps }}")

    post "/admin/customize/form-templates/#{form_template.id}/translations/preview.json",
         params: {
           answers: { steps: "猫" }.to_json,
         }

    expect(response.status).to eq(200)
    expect(response.parsed_body["raw"]).to eq("## Report\n猫")
  end

  it "rejects a moderator's translation update" do
    sign_in(moderator)
    service = FormTemplateTranslations.new(form_template)
    put "/admin/customize/form-templates/#{form_template.id}/translations.json",
        params: {
          locale: "fr",
          revision: service.revision,
          changes: [{ key: "name", text: "Rapport" }],
        },
        as: :json
    expect(response.status).to eq(404)
    expect(form_template.localizations).to be_empty
  end

  it "rejects a stale edit of a translation after another editor saves" do
    sign_in(admin)
    path = "/admin/customize/form-templates/#{form_template.id}/translations.json"
    service = FormTemplateTranslations.new(form_template)
    localization =
      service.save_manual!(
        locale: "fr",
        revision: service.revision,
        changes: [{ key: "name", text: "Rapport" }],
      )
    get path, params: { locale: "fr" }
    data = response.parsed_body
    name = data["entries"].find { |entry| entry["key"] == "name" }
    put path,
        params: {
          locale: "fr",
          revision: data["revision"],
          changes: [{ key: "name", version: name["version"], text: "Nouveau rapport" }],
        },
        as: :json
    expect(response.status).to eq(200)
    put path,
        params: {
          locale: "fr",
          revision: data["revision"],
          changes: [{ key: "name", version: name["version"], text: "Ancien rapport" }],
        },
        as: :json
    expect(response.status).to eq(409)
    expect(localization.reload.entries["name"]["text"]).to eq("Nouveau rapport")
  end

  it "rejects unsupported HTML in translated descriptions" do
    sign_in(admin)
    fields = YAML.safe_load(form_template.template)
    fields.first["attributes"]["description"] = "Helpful text"
    form_template.update!(template: YAML.dump(fields))
    path = "/admin/customize/form-templates/#{form_template.id}/translations.json"
    get path, params: { locale: "fr" }
    data = response.parsed_body
    description = data["entries"].find { |entry| entry["kind"] == "description" }
    put path,
        params: {
          locale: "fr",
          revision: data["revision"],
          changes: [{ key: description["key"], text: "<strong>Texte utile</strong>" }],
        },
        as: :json
    expect(response.status).to eq(400)
    expect(response.parsed_body["errors"].join).to include(
      I18n.t("form_templates.errors.unsafe_translation"),
    )
    expect(form_template.localizations).to be_empty
  end

  it "lists translatable fields in a legacy template with missing field information" do
    sign_in(admin)
    original_template = form_template.template
    form_template.update!(template: form_template.template + <<~YAML)
      - type: input
        id: legacy-field
        attributes:
          label: Legacy field
    YAML
    service = FormTemplateTranslations.new(form_template)
    legacy_entry = service.editor_entries(nil).find { |entry| entry[:field_id] == "legacy-field" }
    localization =
      service.save_manual!(
        locale: "fr",
        revision: service.revision,
        changes: [{ key: legacy_entry[:key], text: "Champ existant" }],
      )
    form_template.update_columns(
      template: form_template.template.sub("id: legacy-field", "id:") + <<~YAML,
        - type: input
          attributes:
            label: Missing ID
        - id: missing-type
          attributes:
            label: Missing type
        - type: input
          id: invalid-attributes
          attributes: invalid
      YAML
    )

    get "/admin/customize/form-templates/#{form_template.id}/translations.json",
        params: {
          locale: "fr",
        }

    expect(response.status).to eq(200)
    expect(response.parsed_body["entries"].map { |entry| entry["source"] }).to contain_exactly(
      form_template.name,
      "Reproduction steps",
      "Enter the steps",
    )

    SiteSetting.max_form_template_content_length = 10
    SiteSetting.max_form_template_title_length = 10
    put "/admin/customize/form-templates/#{form_template.id}/translations.json",
        params: {
          locale: "fr",
          revision: response.parsed_body["revision"],
          changes: [{ key: "name", text: "Rapport" }],
        },
        as: :json
    expect(response.status).to eq(200)
    expect(localization.reload.entries[legacy_entry[:key]]).to include("text" => "Champ existant")

    post "/admin/customize/form-templates/#{form_template.id}/translations/preview.json",
         params: {
           answers: { steps: "Sample answer" }.to_json,
         }
    expect(response.status).to eq(400)
    expect(response.parsed_body["errors"].join).to include(
      "Correct and save the original form template before previewing its translations.",
    )

    form_template.update_columns(template: "[")
    get "/admin/customize/form-templates/#{form_template.id}/translations.json",
        params: {
          locale: "fr",
        }
    expect(response.status).to eq(200)
    expect(response.parsed_body["entries"].map { |entry| entry["key"] }).to eq(["name"])
    post "/admin/customize/form-templates/#{form_template.id}/translations/preview.json",
         params: {
           answers: {}.to_json,
         }
    expect(response.status).to eq(400)

    SiteSetting.max_form_template_content_length = 5000
    SiteSetting.max_form_template_title_length = 100
    form_template.update!(template: original_template)
    expect(localization.reload.entries.keys).to eq(["name"])
  end

  it "explains the individual and total translation length limits" do
    sign_in(admin)
    SiteSetting.max_form_template_content_length = 100
    SiteSetting.max_form_template_title_length = 10
    path = "/admin/customize/form-templates/#{form_template.id}/translations.json"
    get path, params: { locale: "fr" }
    entries = response.parsed_body["entries"]
    revision = response.parsed_body["revision"]
    label = entries.find { |entry| entry["kind"] == "label" }
    placeholder = entries.find { |entry| entry["kind"] == "placeholder" }

    put path,
        params: {
          locale: "fr",
          revision:,
          changes: [{ key: label["key"], text: "a" * 101 }],
        },
        as: :json
    expect(response.status).to eq(400)
    expect(response.parsed_body["errors"].join).to include(
      "The translation must be at most 100 characters.",
    )

    put path,
        params: {
          locale: "fr",
          revision:,
          changes: [
            { key: label["key"], text: "a" * 60 },
            { key: placeholder["key"], text: "b" * 60 },
          ],
        },
        as: :json
    expect(response.status).to eq(400)
    expect(response.parsed_body["errors"].join).to include(
      "All translations for this language must total at most 110 characters.",
    )
    expect(form_template.localizations).to be_empty
  end
end
