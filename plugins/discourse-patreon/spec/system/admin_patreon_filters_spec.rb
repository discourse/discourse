# frozen_string_literal: true

describe "Admin Patreon filters" do
  fab!(:admin)

  before do
    SiteSetting.patreon_enabled = true
    sign_in(admin)
  end

  # parity: plugin-patreon.filters.unconfigured
  it "sends admins without creator tokens to Patreon's Settings tab" do
    visit("/admin/plugins/discourse-patreon/filters")
    find(".patreon-unconfigured .btn").click

    expect(page).to have_css(".admin-feature-item[data-feature-id='patreon']")
    expect(page).to have_current_path("/admin/plugins/discourse-patreon/settings")
  end
end
