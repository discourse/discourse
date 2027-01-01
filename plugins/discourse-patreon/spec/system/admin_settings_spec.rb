# frozen_string_literal: true

RSpec.describe "Patreon admin settings" do
  fab!(:admin)

  before do
    SiteSetting.patreon_enabled = true
    sign_in(admin)
  end

  # parity: plugin-patreon.settings
  it "lists the plugin's site settings on its Settings tab" do
    visit("/admin/plugins/discourse-patreon/settings")

    expect(PageObjects::Pages::AdminSiteSettings.new).to have_setting("patreon_enabled")
  end
end
