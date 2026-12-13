# frozen_string_literal: true

RSpec.describe FormTemplateLocalization do
  fab!(:form_template) { Fabricate(:form_template, locale: "en", template: <<~YAML) }
        - type: dropdown
          id: browser
          attributes:
            label: Browser
            description: Choose your browser.
            none_label: Select a browser
          choices:
            - Firefox
            - Chrome
            - 2.0
        - type: input
          id: version
          attributes:
            placeholder: Enter a version
      YAML

  it "enforces one localization per form template and locale" do
    Fabricate(:form_template_localization, form_template:, locale: "fr")
    localization = Fabricate.build(:form_template_localization, form_template:, locale: "fr")

    expect(localization).not_to be_valid
    expect(localization.errors.of_kind?(:locale, :taken)).to eq(true)
  end

  it "requires a supported locale other than the source language" do
    [nil, "foo", "fr|es", "en_GB"].each do |locale|
      localization = Fabricate.build(:form_template_localization, form_template:, locale:)

      expect(localization).not_to be_valid
      expect(localization.errors[:locale]).to be_present
    end
  end

  it "accepts authored copy with source choice keys and safe description HTML" do
    translations = {
      "browser" => {
        "label" => "Navigateur",
        "description" => '<a href="https://example.com/">Aide</a>',
        "none_label" => "Sélectionnez un navigateur",
        "choices" => {
          "Firefox" => "Autre",
          "Chrome" => "Autre",
        },
      },
      "version" => {
        "placeholder" => "Entrez une version",
      },
    }

    localization = Fabricate(:form_template_localization, form_template:, translations:)

    expect(localization.reload.translations).to eq(translations)
  end

  it "rejects malformed, unauthored, structural, and unsafe translations" do
    [
      nil,
      [],
      { "browser" => "Navigateur" },
      { "browser" => { "required" => "yes" } },
      { "browser" => { "label" => false } },
      { "browser" => { "label" => " " } },
      { "browser" => { "label" => "a\0b" } },
      { "browser" => { "description" => "<div>No</div>" } },
      { "browser" => { "description" => '<a href="javascript:;">No</a>' } },
      { "browser" => { "placeholder" => "Browser" } },
      { "browser" => { "choices" => ["Alternate"] } },
      { "browser" => { "choices" => { "Other" => "Alternate" } } },
      { "browser" => { "choices" => { "Firefox" => 1 } } },
      { "unknown" => { "label" => "Navigateur" } },
      { "version" => { "label" => "Version" } },
    ].each do |translations|
      localization = Fabricate.build(:form_template_localization, form_template:, translations:)

      expect(localization).not_to be_valid
      expect(localization.errors[:translations]).to be_present
    end
  end

  it "limits the total serialized length of the overlay" do
    SiteSetting.max_form_template_content_length = 50
    localization =
      Fabricate.build(
        :form_template_localization,
        form_template:,
        translations: {
          "browser" => {
            "label" => "a" * 50,
          },
        },
      )

    expect(localization).not_to be_valid
    expect(localization.errors.of_kind?(:translations, :too_long)).to eq(true)
    expect(localization.errors[:translations].join).to include("fr", "50")
  end

  it "is destroyed together with its form template" do
    localization = Fabricate(:form_template_localization, form_template:)

    expect { form_template.destroy! }.to change {
      FormTemplateLocalization.exists?(localization.id)
    }.to false
  end
end
