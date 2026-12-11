# frozen_string_literal: true

describe "Admin Site Setting Category Bulk Action" do
  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }
  let(:banner) { PageObjects::Components::DFloatingControlBar.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  fab!(:admin)

  before { sign_in(admin) }

  def dirty_banner_text(count)
    ActionView::Base.full_sanitizer.sanitize(
      I18n.t("admin_js.admin.site_settings.dirty_banner", count:),
    )
  end

  it "prompts about unsaved settings when navigating away" do
    page.visit("/admin/config/notifications")

    settings_page.fill_setting("max_mentions_per_post", 2)

    expect(banner).to be_visible
    expect(banner.element).to have_text(dirty_banner_text(1))

    settings_page.find(".admin-sidebar-nav-link[data-link-name='admin_login']").click

    expect(settings_page).to have_current_path("/admin/config/notifications")

    expect(dialog).to be_open
    expect(dialog).to have_content(dirty_banner_text(1))

    dialog.click_no

    expect(settings_page).to have_current_path("/admin/config/login-and-authentication")
  end
end
