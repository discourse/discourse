# frozen_string_literal: true

describe "Admin Site Setting Bulk Action" do
  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }
  let(:banner) { PageObjects::Components::DFloatingControlBar.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  fab!(:admin)

  before { sign_in(admin) }

  it "saves multiple site settings" do
    settings_page.visit_category("required")

    expect(banner).to be_hidden

    settings_page.fill_setting("title", "The Shell")
    settings_page.fill_setting("site_description", "A cool place")

    expect(banner).to be_visible
    expect(banner.element).to have_text("You have 2 unsaved changes")

    banner.click_save

    expect(banner).to be_hidden
    expect(settings_page).to have_overridden_setting("title", value: "The Shell")
    expect(settings_page).to have_overridden_setting("site_description", value: "A cool place")
  end

  it "lets the admin cancel a bulk save and then confirm each setting on the next attempt" do
    settings_page.visit("min_password")
    settings_page.fill_setting("min_password_length", 12)
    settings_page.fill_setting("min_admin_password_length", 13)

    expect(banner).to be_visible
    expect(banner.element).to have_text("You have 2 unsaved changes")

    banner.click_save

    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t(
        "admin_js.admin.site_settings.requires_confirmation_messages.min_password_length.prompt",
      ),
    )
    dialog.click_yes

    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t(
        "admin_js.admin.site_settings.requires_confirmation_messages.min_admin_password_length.prompt",
      ),
    )
    dialog.click_no

    expect(banner).to be_visible
    expect(banner.element).to have_text("You have 2 unsaved changes")

    banner.click_save

    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t(
        "admin_js.admin.site_settings.requires_confirmation_messages.min_password_length.prompt",
      ),
    )
    dialog.click_yes

    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t(
        "admin_js.admin.site_settings.requires_confirmation_messages.min_admin_password_length.prompt",
      ),
    )
    dialog.click_yes

    expect(settings_page).to have_overridden_setting("min_password_length", value: 12)
    expect(settings_page).to have_overridden_setting("min_admin_password_length", value: 13)
  end

  it "pops up an error when saving invalid settings" do
    settings_page.visit_category("required")
    settings_page.fill_setting("title", "The Shell")
    settings_page.fill_setting("contact_email", "Ooops")

    expect(banner).to be_visible
    expect(banner.element).to have_text("You have 2 unsaved changes")

    banner.click_save

    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t("js.generic_error_with_reason", error: "contact_email: Invalid email address."),
    )
    dialog.click_ok

    expect(banner).to be_visible
    expect(banner.element).to have_text("You have 2 unsaved changes")
  end

  it "keeps unsaved settings across filters and asks before leaving the settings page" do
    settings_page.visit_category("required")

    settings_page.fill_setting("title", "The Shell")
    settings_page.fill_setting("site_description", "A cool place")

    expect(banner).to be_visible
    expect(banner.element).to have_text("You have 2 unsaved changes")

    settings_page.clear_search.type_in_search("logo")

    expect(settings_page).to have_no_setting("title")
    expect(banner.element).to have_text("You have 2 unsaved changes")

    settings_page.clear_search.type_in_search("category:required")

    expect(settings_page).to have_overridden_setting("title", value: "The Shell")
    expect(settings_page).to have_overridden_setting("site_description", value: "A cool place")

    settings_page.find(".admin-sidebar-nav-link", text: "Dashboard").click

    expect(settings_page).to have_current_path("/admin/all-settings", ignore_query: true)

    expect(dialog).to be_open
    expect(dialog).to have_content("You have 2 unsaved changes")

    page.send_keys(:escape)

    expect(dialog).to be_closed
    expect(settings_page).to have_current_path("/admin/all-settings", ignore_query: true)
    expect(banner.element).to have_text("You have 2 unsaved changes")

    settings_page.find(".admin-sidebar-nav-link", text: "Dashboard").click
    dialog.click_no

    expect(settings_page).to have_current_path("/admin/features/analytics/dashboard/highlights")
  end
end
