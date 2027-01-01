# frozen_string_literal: true

describe "Admin Site Setting Requires Confirmation" do
  with_select_controls(false)

  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  fab!(:admin)

  before do
    SiteSetting.min_password_length = 10
    sign_in(admin)
  end

  # parity: all-settings.requires-confirmation.explains-password-change-cancel-confirm
  it "explains the password change and lets the admin cancel or confirm it with either submission method" do
    settings_page.visit("min_password_length")
    settings_page.change_number_setting("min_password_length", 12)
    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t(
        "admin_js.admin.site_settings.requires_confirmation_messages.min_password_length.prompt",
      ),
    )
    expect(dialog).to have_content(
      I18n.t(
        "admin_js.admin.site_settings.requires_confirmation_messages.min_password_length.confirm",
      ),
    )
    dialog.click_no
    expect(dialog).to be_closed
    expect(settings_page).to have_no_overridden_setting("min_password_length")

    settings_page.submit_setting_with_keyboard("min_password_length", 12)
    expect(dialog).to be_open
    dialog.click_yes
    expect(dialog).to be_closed
    expect(settings_page).to have_overridden_setting("min_password_length", value: 12)
  end

  # parity: all-settings.requires-confirmation.warns-users-removed-languages-will
  it "warns that users of removed languages will use the site default" do
    SiteSetting.allowed_user_locales = "fr|ja"
    settings_page.visit("allowed_user_locales")
    settings_page.remove_list_value("allowed_user_locales", "ja")
    settings_page.save_setting("allowed_user_locales")

    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t(
        "admin_js.admin.site_settings.requires_confirmation_messages.allowed_user_locales.prompt",
      ),
    )
    dialog.click_no
    settings_page.visit("allowed_user_locales")
    expect(settings_page).to have_list_values("allowed_user_locales", %w[fr ja])

    settings_page.remove_list_value("allowed_user_locales", "ja")
    settings_page.save_setting("allowed_user_locales")
    dialog.click_yes
    expect(dialog).to be_closed
    settings_page.visit("allowed_user_locales")
    expect(settings_page).to have_list_values("allowed_user_locales", ["fr"])
  end

  context "with simple_on_enable confirmation type" do
    # parity: all-settings.requires-confirmation.confirmation-enabling-setting
    it "shows confirmation when enabling the setting" do
      settings_page.visit("can_permanently_delete")
      settings_page.toggle_bool_setting("can_permanently_delete")
      expect(dialog).to be_open
      expect(dialog).to have_content(
        I18n.t(
          "admin_js.admin.site_settings.requires_confirmation_messages.can_permanently_delete.prompt",
        ),
      )
    end

    # parity: all-settings.requires-confirmation.not-show-confirmation-disabling-setting
    it "does not show confirmation when disabling the setting" do
      SiteSetting.can_permanently_delete = true
      settings_page.visit("can_permanently_delete")
      settings_page.toggle_bool_setting("can_permanently_delete")
      expect(dialog).to be_closed
    end

    # parity: all-settings.requires-confirmation.explains-effect-enabling-mcp-server
    it "explains the effect of enabling the MCP server" do
      SiteSetting.mcp_server_enabled = false
      settings_page.visit("mcp_server_enabled")
      settings_page.toggle_bool_setting("mcp_server_enabled")

      expect(dialog).to be_open
      expect(dialog).to have_content(
        I18n.t(
          "admin_js.admin.site_settings.requires_confirmation_messages.mcp_server_enabled.prompt",
        ),
      )
      expect(dialog).to have_content(
        I18n.t(
          "admin_js.admin.site_settings.requires_confirmation_messages.mcp_server_enabled.confirm",
        ),
      )
    end
  end

  context "with simple_on_disable confirmation type" do
    # parity: all-settings.requires-confirmation.confirmation-disabling-setting-but-not
    it "shows confirmation when disabling the setting but not when enabling it" do
      settings_page.visit("content_security_policy")
      settings_page.toggle_bool_setting("content_security_policy")
      expect(dialog).to be_open
      expect(dialog).to have_content(
        I18n.t(
          "admin_js.admin.site_settings.requires_confirmation_messages.content_security_policy.prompt",
        ),
      )
      dialog.click_yes
      expect(dialog).to be_closed
      expect(settings_page).to have_overridden_setting("content_security_policy")

      settings_page.toggle_bool_setting("content_security_policy")
      expect(dialog).to be_closed
      expect(settings_page).to have_no_overridden_setting("content_security_policy")
    end
  end
end
