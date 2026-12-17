# frozen_string_literal: true

describe "Chat in the new admin navigation" do
  fab!(:admin)

  before do
    chat_system_bootstrap
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "shows every setting chat places with admin_tab in its settings.yml, and one switch" do
    visit "/admin/features/talk-together/chat"

    expect(page).to have_current_path("/admin/features/talk-together/chat/settings")
    expect(page).to have_css(".admin-feature-status [data-setting='chat_enabled']")
    expect(page).to have_no_css(".row.setting[data-setting='chat_enabled']")
    expect(page).to have_css(".row.setting[data-setting='enable_public_channels']")
    expect(page).to have_css(".row.setting[data-setting='chat_preferred_index']")
    expect(page).to have_css(".admin-feature-item__tab:last-child[data-tab-id='settings']")
  end
end
