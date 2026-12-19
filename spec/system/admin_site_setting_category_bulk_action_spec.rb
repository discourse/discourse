# frozen_string_literal: true

describe "Admin Site Setting Category Bulk Action" do
  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }
  let(:banner) { PageObjects::Components::DFloatingControlBar.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  fab!(:admin)

  before { sign_in(admin) }

  it "prompts about unsaved settings when navigating away" do
    page.visit("/admin/config/notifications")

    find(".admin-settings-form input[name='max_mentions_per_post']").fill_in(with: 2)

    expect(banner).to be_visible
    expect(banner.element).to have_text("You have 1 unsaved change")

    PageObjects::Components::NavigationMenu::Sidebar
      .new
      .find_section_link("admin_ia_section_community")
      .click

    expect(settings_page).to have_current_path("/admin/features/site/notifications/settings")

    expect(dialog).to be_open
    expect(dialog).to have_content("You have 1 unsaved change")

    dialog.click_no

    expect(settings_page).to have_current_path("/admin/features/community")
  end
end
