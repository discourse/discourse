# frozen_string_literal: true

describe "Signing in after an unfinished registration" do
  fab!(:user) { Fabricate(:user, active: false, password: "original-password-123") }
  let(:email_token) { Fabricate(:email_token, user:, scope: EmailToken.scopes[:email_login]) }
  let(:login_page) { PageObjects::Pages::EmailLoginSecurity.new }

  before { SiteSetting.enable_local_logins_via_email = true }

  it "explains password removal before signing the email owner in" do
    login_page.open_email_link(email_token.token)
    expect(page).to have_content(I18n.t("js.email_login.password_removal_explanation"))
    expect(page).to have_no_css(".header-dropdown-toggle.current-user")
    login_page.confirm_email_login
    expect(page).to have_current_path("/")
    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(page).to have_no_css(".global-notice .alert")
    expect(page).to have_no_field("Password")

    using_session(:other_browser) do
      password_login = PageObjects::Pages::Login.new
      password_login.open.fill(username: user.username, password: "original-password-123")
      password_login.click_login
      expect(page).to have_css(".alert-error")
      expect(page).to have_no_css(".header-dropdown-toggle.current-user")
    end
  end

  it "explains password removal before security key authentication" do
    Fabricate(:user_security_key, user:)

    login_page.open_email_link(email_token.token)

    expect(page).to have_content(I18n.t("js.email_login.password_removal_explanation"))
    expect(page).to have_button(I18n.t("js.login.security_key_authenticate"))
    expect(page).to have_no_css(".header-dropdown-toggle.current-user")
  end

  it "explains password removal after verifying the code and before signing in" do
    SiteSetting.enable_local_logins_via_code = true
    Jobs.run_immediately!
    login_page.request_login_code(user.email)
    wait_for { ActionMailer::Base.deliveries.present? }
    login_page.enter_login_code(ActionMailer::Base.deliveries.last.subject[/(\d{6})/, 1])
    expect(page).to have_content(I18n.t("js.email_login.password_removal_explanation"))
    expect(page).to have_no_css(".header-dropdown-toggle.current-user")
    login_page.confirm_code_login
    expect(page).to have_current_path("/")
    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(page).to have_no_css(".global-notice .alert")
    expect(page).to have_no_field("Password")
  end
end
