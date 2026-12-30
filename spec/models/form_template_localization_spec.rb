# frozen_string_literal: true

RSpec.describe FormTemplateLocalization do
  fab!(:form_template) { Fabricate(:form_template, locale: "en", template: <<~YAML) }
        - type: dropdown
          id: browser
          attributes:
            label: Browser
            description: Choose your browser.
          choices:
            - Firefox
            - Chrome
      YAML

  def entry(text, source)
    { "text" => text, "source" => source }
  end

  it "enforces one localization per form template and locale" do
    Fabricate(:form_template_localization, form_template:, locale: "fr")
    localization = Fabricate.build(:form_template_localization, form_template:, locale: "fr")

    expect(localization).not_to be_valid
    expect(localization.errors.of_kind?(:locale, :taken)).to eq(true)
  end

  it "requires a supported locale other than the source language" do
    [nil, "foo", "en_GB"].each do |locale|
      localization = Fabricate.build(:form_template_localization, form_template:, locale:)

      expect(localization).not_to be_valid
      expect(localization.errors[:locale]).to be_present
    end
  end

  it "rejects malformed entries and unsafe description HTML" do
    [
      { "fields" => { "browser" => { "label" => "Navigateur" } } },
      { "fields" => { "browser" => { "label" => entry(" ", "Browser") } } },
      {
        "fields" => {
          "browser" => {
            "description" => entry("<script>alert(1)</script>", "Choose your browser."),
          },
        },
      },
      {},
    ].each do |translations|
      localization = Fabricate.build(:form_template_localization, form_template:, translations:)

      expect(localization).not_to be_valid
      expect(localization.errors[:translations]).to be_present
    end
  end

  describe "#overlay" do
    it "shows translated texts and leaves out texts whose source changed" do
      localization =
        Fabricate(
          :form_template_localization,
          form_template:,
          translations: {
            "fields" => {
              "browser" => {
                "label" => entry("Navigateur", "Browser"),
                "description" => entry("Choisissez.", "Choose a browser."),
                "choices" => {
                  "Chrome" => entry("Chrome (Google)", "Chrome"),
                },
              },
            },
          },
        )

      overlay = localization.overlay(FormTemplate::TranslationItems.new(form_template))

      expect(overlay).to eq(
        "browser" => {
          "label" => "Navigateur",
          "choices" => {
            "Chrome" => "Chrome (Google)",
          },
        },
      )
    end
  end
end
