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
end
