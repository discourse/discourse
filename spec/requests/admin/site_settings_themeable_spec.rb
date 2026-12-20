# frozen_string_literal: true

RSpec.describe Admin::SiteSettingsController do
  fab!(:admin)

  before { sign_in(admin) }

  describe "#update" do
    # parity: settings.pbc.themeable-not-saved
    it "refuses a themeable setting in a bulk save and keeps the settings saved before it" do
      SiteSetting.title = "Before"

      put "/admin/site_settings/bulk_update.json",
          params: {
            settings: {
              title: {
                value: "After",
              },
              enable_welcome_banner: {
                value: "false",
              },
            },
          }

      expect(response.status).to eq(422)
      expect(SiteSetting.title).to eq("After")
      expect(response.parsed_body["errors"].first).to include("enable_welcome_banner")
      expect(SiteSetting.enable_welcome_banner(theme_id: SiteSetting.default_theme_id)).to eq(true)
    end
  end
end
