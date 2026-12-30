# frozen_string_literal: true

describe FormTemplate::TranslationSaver do
  fab!(:form_template) do
    Fabricate(:form_template, name: "Bug report", locale: nil, template: <<~YAML)
        - type: dropdown
          id: platform
          attributes:
            label: Platform
            description: See <a href="https://example.com">help</a>.
          choices: [PC]
      YAML
  end

  def change(attribute, text, field_id: "platform", choice: nil, source: nil)
    { field_id:, attribute:, choice:, text:, source: source || "unused" }
  end

  def save(changes, locale: "fr", source_locale: "en")
    described_class.call(form_template:, locale:, source_locale:, changes:)
  end

  it "saves each text with the source it translates, and removes blank texts" do
    localization =
      save(
        [
          change("name", "Rapport de bug", field_id: nil, source: "Bug report"),
          change("label", "Plateforme", source: "Platform"),
          change("choice", "Ordinateur", choice: "PC", source: "PC"),
        ],
      )

    expect(form_template.reload.locale).to eq("en")
    expect(localization.translations).to eq(
      "name" => {
        "text" => "Rapport de bug",
        "source" => "Bug report",
      },
      "fields" => {
        "platform" => {
          "label" => {
            "text" => "Plateforme",
            "source" => "Platform",
          },
          "choices" => {
            "PC" => {
              "text" => "Ordinateur",
              "source" => "PC",
            },
          },
        },
      },
    )

    save([change("label", "", source: "Platform"), change("choice", " ", choice: "PC")])
    expect(localization.reload.translations).to eq(
      "name" => {
        "text" => "Rapport de bug",
        "source" => "Bug report",
      },
    )

    expect(save([change("name", "", field_id: nil)])).to be_nil
    expect(FormTemplateLocalization.exists?(localization.id)).to eq(false)
  end

  it "rejects texts the template no longer has and unsafe descriptions without saving" do
    [
      change("label", "Inconnu", field_id: "missing"),
      change("choice", "Mac", choice: "Mac"),
    ].each do |outdated|
      expect { save([change("label", "Plateforme"), outdated]) }.to raise_error(
        described_class::Outdated,
      )
    end
    expect {
      save([change("label", "Plateforme"), change("description", "<script>alert(1)</script>")])
    }.to raise_error(Discourse::InvalidParameters)

    expect(form_template.reload.localizations).to be_empty
    expect(form_template.locale).to be_nil
  end

  it "does not change the original language to a language that has a translation" do
    save([change("label", "Plateforme")])

    expect { save([], locale: "de", source_locale: "fr") }.to raise_error(
      Discourse::InvalidParameters,
      I18n.t("form_templates.errors.source_locale_has_translation"),
    )
    expect(form_template.reload.locale).to eq("en")
  end
end
