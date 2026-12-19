# frozen_string_literal: true

describe Admin::FormTemplateTranslationsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:localization, :form_template_localization)

  let(:form_template) { localization.form_template }
  let(:path) { "/admin/customize/form-templates/#{form_template.id}/translations" }

  before { SiteSetting.content_localization_enabled = true }

  it "is only available to admins when content localization is enabled" do
    sign_in(moderator)
    get "#{path}.json"
    expect(response.status).to eq(404)

    sign_in(admin)
    SiteSetting.content_localization_enabled = false
    get "#{path}.json"
    expect(response.status).to eq(403)
  end

  it "returns the translatable texts and the saved translations" do
    sign_in(admin)

    get "#{path}.json"

    expect(response.status).to eq(200)
    payload = response.parsed_body["form_template"]
    expect(payload).to include("id" => form_template.id, "locale" => "en")
    expect(payload["items"]).to eq(
      [
        {
          "field_id" => nil,
          "attribute" => "name",
          "choice" => nil,
          "source" => form_template.name,
          "field_label" => nil,
        },
        {
          "field_id" => "name",
          "attribute" => "label",
          "choice" => nil,
          "source" => "Name",
          "field_label" => "Name",
        },
      ],
    )
    expect(payload["localizations"]).to eq(
      [
        {
          "locale" => "fr",
          "entries" => [
            {
              "field_id" => "name",
              "attribute" => "label",
              "choice" => nil,
              "text" => "Nom",
              "source" => "Name",
            },
          ],
        },
      ],
    )
  end

  it "saves the changed texts of one language and deletes a language" do
    sign_in(admin)

    put "#{path}/de.json",
        params: {
          source_locale: "en",
          changes: [
            {
              field_id: "name",
              attribute: "label",
              choice: nil,
              text: "Name (DE)",
              source: "Name",
            },
          ],
        },
        as: :json

    expect(response.status).to eq(200)
    german =
      response.parsed_body.dig("form_template", "localizations").find { _1["locale"] == "de" }
    expect(german["entries"].map { _1["text"] }).to eq(["Name (DE)"])

    delete "#{path}/fr.json"

    expect(response.status).to eq(200)
    expect(form_template.localizations.pluck(:locale)).to eq(["de"])
  end

  # parity: form-templates.translations.invalid-source-locale
  it "rejects a source locale that is not a string" do
    sign_in(admin)

    put "#{path}/de.json", params: { source_locale: ["en"], changes: [] }, as: :json

    expect(response.status).to eq(400)
    expect(form_template.reload.localizations.pluck(:locale)).to eq(["fr"])
  end

  # parity: form-templates.translations.source-locale-translated
  it "rejects a source locale that already has a translation" do
    sign_in(admin)

    put "#{path}/de.json", params: { source_locale: "fr", changes: [] }, as: :json

    expect(response.status).to eq(400)
    expect(response.parsed_body["errors"]).to eq(
      [
        I18n.t(
          "invalid_params",
          message: I18n.t("form_templates.errors.source_locale_has_translation"),
        ),
      ],
    )
    expect(form_template.reload.locale).to eq("en")
  end

  # parity: form-templates.translations.outdated
  it "answers 409 when a change targets a text the template no longer has" do
    sign_in(admin)

    put "#{path}/de.json",
        params: {
          changes: [
            { field_id: "gone", attribute: "label", choice: nil, text: "Weg", source: "Gone" },
          ],
        },
        as: :json

    expect(response.status).to eq(409)
    expect(response.parsed_body["errors"]).to eq(
      [I18n.t("form_templates.errors.translations_outdated")],
    )
    expect(form_template.reload.localizations.pluck(:locale)).to eq(["fr"])
  end
end
