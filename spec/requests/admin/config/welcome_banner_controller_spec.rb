# frozen_string_literal: true

RSpec.describe Admin::Config::WelcomeBannerController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  describe "#index" do
    # parity: welcome-banner.access.staff-shell
    it "redirects staff from the old welcome banner page and hides it from users" do
      [admin, moderator].each do |staff|
        sign_in(staff)
        get "/admin/config/welcome-banner"
        expect(response).to redirect_permanently_to(
          "/admin/features/appearance/interface-and-layout/welcome-banner",
        )
      end

      sign_in(user)
      get "/admin/config/welcome-banner"
      expect(response.status).to eq(404)
    end
  end

  describe "#themes_with_setting" do
    fab!(:default_theme) { Fabricate(:theme, user_selectable: false) }
    fab!(:user_selectable_theme) { Fabricate(:theme, user_selectable: true) }
    fab!(:non_selectable_theme) { Fabricate(:theme, user_selectable: false) }
    fab!(:component) { Fabricate(:theme, component: true) }

    before { SiteSetting.default_theme_id = default_theme.id }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: welcome-banner.enabled-themes
      it "returns user selectable themes and the default theme" do
        get "/admin/config/welcome-banner/themes-with-setting.json"

        expect(response.status).to eq(200)

        themes = response.parsed_body["themes"]
        theme_ids = themes.map { |t| t["id"] }

        expect(theme_ids).to include(default_theme.id)
        expect(theme_ids).to include(user_selectable_theme.id)
        expect(theme_ids).not_to include(non_selectable_theme.id)
      end

      # parity: welcome-banner.enabled-themes
      it "excludes components" do
        get "/admin/config/welcome-banner/themes-with-setting.json"

        expect(response.status).to eq(200)

        theme_ids = response.parsed_body["themes"].map { |t| t["id"] }
        expect(theme_ids).not_to include(component.id)
      end

      # parity: welcome-banner.enabled-themes
      it "returns enable_welcome_banner setting value when present" do
        Fabricate(
          :theme_site_setting,
          theme: user_selectable_theme,
          name: "enable_welcome_banner",
          value: true,
        )

        get "/admin/config/welcome-banner/themes-with-setting.json"

        expect(response.status).to eq(200)

        theme_data = response.parsed_body["themes"].find { |t| t["id"] == user_selectable_theme.id }
        expect(theme_data["enable_welcome_banner"]).to eq(true)
      end

      # parity: welcome-banner.enabled-themes
      it "returns false when the theme explicitly disables the welcome banner" do
        Fabricate(
          :theme_site_setting,
          theme: user_selectable_theme,
          name: "enable_welcome_banner",
          value: false,
        )

        get "/admin/config/welcome-banner/themes-with-setting.json"

        expect(response.status).to eq(200)

        theme_data = response.parsed_body["themes"].find { |t| t["id"] == user_selectable_theme.id }
        expect(theme_data["enable_welcome_banner"]).to eq(false)
      end

      # parity: welcome-banner.enabled-themes
      it "returns the effective default for enable_welcome_banner when setting is not present" do
        get "/admin/config/welcome-banner/themes-with-setting.json"

        expect(response.status).to eq(200)

        theme_data = response.parsed_body["themes"].find { |t| t["id"] == user_selectable_theme.id }
        expect(theme_data["enable_welcome_banner"]).to eq(true)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      # parity: welcome-banner.access.admin-only
      it "denies access with a 403 response" do
        get "/admin/config/welcome-banner/themes-with-setting.json"
        expect(response.status).to eq(403)
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: welcome-banner.access.admin-only
      it "denies access with a 404 response" do
        get "/admin/config/welcome-banner/themes-with-setting.json"
        expect(response.status).to eq(404)
      end
    end
  end
end
