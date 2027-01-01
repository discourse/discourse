# frozen_string_literal: true

describe "Admin Welcome Banner Config" do
  with_select_controls(false)

  fab!(:admin)
  let(:config_page) { PageObjects::Pages::AdminWelcomeBannerConfig.new }

  before do
    sign_in(admin)
    SiteSetting.allowed_user_locales = "all"
  end

  after { I18n.reload! }

  describe "locale selector" do
    # parity: welcome-banner.locale
    it "displays a locale selector" do
      config_page.visit
      expect(config_page).to have_locale_selector
    end

    # parity: welcome-banner.locale
    it "switches between locales and loads appropriate translations" do
      TranslationOverride.upsert!(
        "fr",
        "js.welcome_banner.header.new_members",
        "Bienvenue %{preferred_display_name}!",
      )
      TranslationOverride.upsert!("fr", "js.welcome_banner.search_placeholder", "Rechercher")

      config_page.visit

      expect(config_page.header_new_members_value).to eq("Welcome, %{preferred_display_name}!")
      expect(config_page.search_placeholder_value).to eq("Search")

      config_page.select_locale("fr")

      expect(config_page.header_new_members_value).to eq("Bienvenue %{preferred_display_name}!")
      expect(config_page.search_placeholder_value).to eq("Rechercher")
    end

    # parity: welcome-banner.texts
    it "saves translations to the selected locale" do
      config_page.visit

      config_page.select_locale("fr")

      config_page.fill_header_new_members("Bonjour %{preferred_display_name}!")
      config_page.submit

      expect(config_page).to have_saved_message

      french_override =
        TranslationOverride.find_by(
          locale: "fr",
          translation_key: "js.welcome_banner.header.new_members",
        )
      expect(french_override.value).to eq("Bonjour %{preferred_display_name}!")

      config_page.visit
      expect(config_page.header_new_members_value).to eq("Welcome, %{preferred_display_name}!")
    end

    # parity: welcome-banner.locale
    it "does not overwrite existing translation overrides when switching locales without changes" do
      TranslationOverride.upsert!(
        "fr",
        "js.welcome_banner.header.new_members",
        "Bienvenue %{preferred_display_name}!",
      )

      override =
        TranslationOverride.find_by(
          locale: "fr",
          translation_key: "js.welcome_banner.header.new_members",
        )
      timestamp_before = override.updated_at

      config_page.visit
      config_page.select_locale("fr")
      expect(config_page.header_new_members_value).to eq("Bienvenue %{preferred_display_name}!")

      config_page.submit
      expect(config_page).to have_saved_message

      override.reload
      expect(override.updated_at).to eq_time(timestamp_before)
    end
  end

  describe "in the Appearance › Interface & layout › Welcome banner tab" do
    before { SiteSetting.admin_new_navigation = true }

    it "saves the banner in place, and today's URL opens the tab" do
      config_page.visit

      expect(page).to have_current_path(
        "/admin/features/appearance/interface-and-layout/welcome-banner",
      )
      expect(page).to have_css(".admin-feature-tab__page-embed .admin-welcome-banner-form")

      config_page.fill_header_new_members("Hello %{preferred_display_name}!")
      config_page.submit

      expect(config_page).to have_saved_message
      expect(
        TranslationOverride.find_by(
          locale: "en",
          translation_key: "js.welcome_banner.header.new_members",
        ).value,
      ).to eq("Hello %{preferred_display_name}!")
    end
  end
end
