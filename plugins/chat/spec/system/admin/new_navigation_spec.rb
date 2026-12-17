# frozen_string_literal: true

describe "Chat in the new admin navigation" do
  fab!(:admin)

  before do
    chat_system_bootstrap
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "shows the settings chat places with admin_tab in its settings.yml" do
    visit "/admin/features/talk-together/chat/settings"

    expect(page).to have_css("[data-setting='chat_enabled']")
    expect(page).to have_no_css("[data-setting='chat_preferred_index']")

    find(".admin-feature-tab__advanced").click
    expect(page).to have_css("[data-setting='chat_preferred_index']")
  end
end
