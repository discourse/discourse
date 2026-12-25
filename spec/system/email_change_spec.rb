# frozen_string_literal: true

describe "Changing email" do
  fab!(:password) { "mysupersecurepassword" }
  fab!(:user) { Fabricate(:user, active: true, password: password) }
  let(:new_email) { "newemail@example.com" }
  let(:user_preferences_security_page) { PageObjects::Pages::UserPreferencesSecurity.new }
  let(:user_preferences_page) { PageObjects::Pages::UserPreferences.new }

  before { Jobs.run_immediately! }

  def generate_confirm_link(target_email = new_email)
    ActionMailer::Base.deliveries.clear
    visit "/my/preferences/account"

    email_dropdown = PageObjects::Components::SelectKit.new(".email-dropdown")
    expect(email_dropdown.visible?).to eq(true)
    email_dropdown.select_row_by_value("updateEmail")

    find("#change-email").fill_in with: target_email

    find(".save-button button").click

    wait_for(timeout: Capybara.default_max_wait_time * 2) do
      ActionMailer::Base.deliveries.count === 1
    end

    if user.admin?
      get_link_from_email(:old, target_email)
    else
      get_link_from_email(:new, target_email)
    end
  end

  def get_link_from_email(type, target_email = new_email)
    mail = ActionMailer::Base.deliveries.last
    expect(mail.to).to contain_exactly(type == :new ? target_email : user.email)

    mail.body.to_s[%r{/u/confirm-#{type}-email/\S+}, 0]
  end

  it "allows regular users to change email directly and with totp 2fa while logged in or logged out",
     dump_threads_on_failure: true do
    sign_in user

    visit generate_confirm_link(new_email)
    find(".confirm-new-email .btn-primary").click
    expect(page).to have_css(".dialog-body", text: I18n.t("js.user.change_email.confirm_success"))
    find(".dialog-footer .btn-primary").click
    expect(user.reload.primary_email.email).to eq(new_email)

    SiteSetting.hide_email_address_taken = false
    totp_email = "totp_logged_in@example.com"
    second_factor = Fabricate(:user_second_factor_totp, user: user)

    visit generate_confirm_link(totp_email)
    find(".confirm-new-email .btn-primary").click
    find(".second-factor-token-input").fill_in with: second_factor.totp_object.now
    find("button[type=submit]").click
    expect(user.reload.primary_email.email).to eq(totp_email)

    SiteSetting.hide_email_address_taken = true
    second_factor.destroy!
    logged_out_totp_email = "totp_logged_out@example.com"
    logged_out_second_factor = Fabricate(:user_second_factor_totp, user: user)

    confirm_link = generate_confirm_link(logged_out_totp_email)
    Capybara.reset_sessions! # log out

    visit confirm_link
    find(".confirm-new-email .btn-primary").click
    find(".second-factor-token-input").fill_in with: logged_out_second_factor.totp_object.now
    find("button[type=submit]:not([disabled])").click
    expect(user.reload.primary_email.email).to eq(logged_out_totp_email)
  end

  it "works when user has webauthn 2fa" do
    with_security_key(user) do
      sign_in user
      visit generate_confirm_link

      find(".confirm-new-email .btn-primary").click
      find("#security-key-authenticate-button").click

      try_until_success(
        reason: "Something about webauthn.js that we can't seem to track properly",
      ) { expect(user.reload.primary_email.email).to eq(new_email) }
    end
  end

  it "makes admins verify old email while logged in and while logged out" do
    user.update!(admin: true)
    sign_in user

    confirm_old_link = generate_confirm_link(new_email)

    # Confirm old email
    visit confirm_old_link
    find(".confirm-old-email .btn-primary").click
    expect(page).to have_css(
      ".dialog-body",
      text: I18n.t("js.user.change_email.authorizing_old.confirm_success"),
    )
    find(".dialog-footer .btn-primary").click

    # Confirm new email
    wait_for(timeout: Capybara.default_max_wait_time * 2) do
      ActionMailer::Base.deliveries.count === 2
    end

    confirm_new_link = get_link_from_email(:new, new_email)

    visit confirm_new_link
    find(".confirm-new-email .btn-primary").click
    expect(page).to have_css(".dialog-body", text: I18n.t("js.user.change_email.confirm_success"))
    find(".dialog-footer .btn-primary").click
    expect(user.reload.primary_email.email).to eq(new_email)

    logged_out_admin_email = "admin_logged_out@example.com"
    confirm_old_link = generate_confirm_link(logged_out_admin_email)

    Capybara.reset_sessions! # log out

    # Confirm old email
    visit confirm_old_link
    find(".confirm-old-email .btn-primary").click
    expect(page).to have_css(
      ".dialog-body",
      text: I18n.t("js.user.change_email.authorizing_old.confirm_success"),
    )
    find(".dialog-footer .btn-primary").click

    # Confirm new email
    wait_for(timeout: Capybara.default_max_wait_time * 2) do
      ActionMailer::Base.deliveries.count === 2
    end

    confirm_new_link = get_link_from_email(:new, logged_out_admin_email)

    visit confirm_new_link
    find(".confirm-new-email .btn-primary").click
    expect(page).to have_css(".dialog-body", text: I18n.t("js.user.change_email.confirm_success"))
    find(".dialog-footer .btn-primary").click
    expect(user.reload.primary_email.email).to eq(logged_out_admin_email)
  end
end
