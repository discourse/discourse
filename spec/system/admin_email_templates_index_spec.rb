# frozen_string_literal: true

describe "Admin Email Templates Page" do
  fab!(:admin)

  let(:email_templates_page) { PageObjects::Pages::AdminEmailTemplatesIndex.new }

  before { sign_in(admin) }

  # parity: email.templates.list
  # parity: email.templates.edit-link
  it "navigates to the email template edit page when clicking the Edit button" do
    email_templates_page.visit

    email_templates_page.template("user_notifications.account_exists").edit_button.click

    expect(page).to have_current_path("/admin/email/templates/user_notifications.account_exists")
  end

  # parity: email.templates.edit-link
  # parity: email.templates.back-position
  it "opens a template by its name, and Back returns to the same place in the list" do
    SiteSetting.admin_new_navigation = true
    email_templates_page.visit
    email_templates_page.scroll_to_template("user_notifications.user_replied_pm")
    scroll_position = email_templates_page.scroll_position
    expect(scroll_position).to be > 0

    email_templates_page.template("user_notifications.user_replied_pm").name_cell.click

    expect(page).to have_current_path(
      "/admin/features/site/email-settings/templates/user_notifications.user_replied_pm",
    )

    page.go_back

    try_until_success { expect(email_templates_page.scroll_position).to eq(scroll_position) }
  end

  describe "filter controls" do
    # parity: email.templates.filter
    it "finds the same template by name and by ID" do
      email_templates_page.visit

      email_templates_page.filter_controls.type_in_search("Account already")

      expect(email_templates_page).to have_exact_count_templates_shown(1)
      expect(
        email_templates_page.template("user_notifications.account_exists").name_cell.text.strip,
      ).to eq("Account already exists")

      email_templates_page.filter_controls.clear_search
      expect(
        email_templates_page.template("user_notifications.user_replied_pm").name_cell,
      ).to be_visible

      email_templates_page.filter_controls.type_in_search("user_notifications.account_exists")

      expect(email_templates_page).to have_exact_count_templates_shown(1)
      expect(
        email_templates_page.template("user_notifications.account_exists").name_cell.text.strip,
      ).to eq("Account already exists")
    end

    # parity: email.templates.filter-overridden
    it "can filter templates to only show overridden ones" do
      TranslationOverride.upsert!(
        I18n.locale,
        "user_notifications.user_replied_pm.text_body_template",
        "some new body",
      )
      email_templates_page.visit

      expect(email_templates_page.only_overridden_checkbox.checked?).to be_falsey

      email_templates_page.only_overridden_checkbox.click

      expect(email_templates_page).to have_exact_count_templates_shown(1)
      expect(email_templates_page.template("user_notifications.user_replied_pm")).to be_overridden
    end
  end
end
