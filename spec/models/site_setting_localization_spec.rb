# frozen_string_literal: true

describe SiteSettingLocalization do
  before { SiteSetting.content_localization_enabled = true }

  describe ".value_for" do
    it "returns the localized setting value for the locale" do
      SiteSetting.site_description = "English description"
      described_class.create!(setting_name: "site_description", locale: "ja", value: "日本語の説明")

      expect(described_class.value_for(:site_description, locale: "ja")).to eq("日本語の説明")
    end

    it "falls back to the site setting value" do
      SiteSetting.site_description = "English description"

      expect(described_class.value_for(:site_description, locale: "ja")).to eq(
        "English description",
      )
    end

    it "falls back to the site setting value when the localized value is blank" do
      SiteSetting.site_description = "English description"
      localization =
        described_class.create!(setting_name: "site_description", locale: "ja", value: "日本語の説明")
      localization.update_column(:value, "")

      expect(described_class.value_for(:site_description, locale: "ja")).to eq(
        "English description",
      )
    end

    it "falls back to a matching base locale" do
      SiteSetting.site_description = "English description"
      described_class.create!(
        setting_name: "site_description",
        locale: "pt",
        value: "Descrição em português",
      )

      expect(described_class.value_for(:site_description, locale: "pt_BR")).to eq(
        "Descrição em português",
      )
    end

    it "normalizes hyphenated locale names" do
      SiteSetting.site_description = "English description"
      described_class.create!(
        setting_name: "site_description",
        locale: "pt-BR",
        value: "Descrição brasileira",
      )

      expect(described_class.value_for(:site_description, locale: "pt-BR")).to eq(
        "Descrição brasileira",
      )
    end

    it "returns the site setting value when showing original content" do
      SiteSetting.site_description = "English description"
      described_class.create!(setting_name: "site_description", locale: "ja", value: "日本語の説明")

      expect(described_class.value_for(:site_description, locale: "ja", show_original: true)).to eq(
        "English description",
      )
    end

    it "returns cooked content for markdown settings" do
      localization =
        described_class.create!(
          setting_name: "extended_site_description",
          locale: "ja",
          value: "これは **説明** です",
        )

      expect(
        described_class.value_for(:extended_site_description, locale: "ja", cooked: true),
      ).to eq(localization.cooked)
    end
  end

  it "rejects settings outside the allowlist" do
    localization =
      described_class.new(setting_name: "contact_email", locale: "ja", value: "example@example.com")

    expect(localization).to be_invalid
  end

  it "rejects settings that are not displayed as localized content" do
    expect(described_class.localizable?("company_url")).to eq(false)
  end

  it "returns only valid localizable settings" do
    described_class.register(:missing_site_setting)

    expect(described_class.localizable?("title")).to eq(true)
    expect(described_class.localizable?("missing_site_setting")).to eq(false)
  ensure
    described_class.registered_settings.delete("missing_site_setting")
  end

  it "loads localizable setting metadata from site settings" do
    expect(SiteSetting.localizable_settings).to include(
      "title" => {
        max_length: 255,
      },
      "site_description" => {
        max_length: 1000,
      },
      "extended_site_description" => {
        cooked: true,
        max_length: 10_000,
      },
    )

    expect(described_class.localizable_settings).to include(
      "title" => {
        max_length: 255,
      },
      "site_description" => {
        max_length: 1000,
      },
      "extended_site_description" => {
        cooked: true,
        max_length: 10_000,
      },
    )
  end

  it "removes metadata when a setting is reloaded without localizable options" do
    settings = new_settings(SiteSettings::LocalProcessProvider.new)
    load_test_setting(
      settings,
      :temporary_localizable_setting,
      "default",
      type: :string,
      localizable: {
        max_length: 20,
      },
    )

    expect(settings.localizable_settings).to include(
      "temporary_localizable_setting" => {
        max_length: 20,
      },
    )

    load_test_setting(settings, :temporary_localizable_setting, "default", type: :string)

    expect(settings.localizable_settings).not_to have_key("temporary_localizable_setting")
  end

  it "rejects cooked content for plain text settings" do
    localization =
      described_class.new(
        setting_name: "site_description",
        locale: "ja",
        value: "日本語の説明",
        cooked: "<p>日本語の説明</p>",
      )

    expect(localization).to be_invalid
  end

  it "regenerates cooked content from the setting value" do
    localization =
      described_class.create!(
        setting_name: "extended_site_description",
        locale: "ja",
        value: "これは **安全** です",
      )

    localization.update!(cooked: "<script>alert('xss')</script>")

    expect(localization.reload.cooked).to include("<strong>安全</strong>")
    expect(localization.cooked).not_to include("<script>")
  end
end
