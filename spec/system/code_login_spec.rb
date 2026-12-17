# frozen_string_literal: true

require "rotp"

describe "Login via email code" do
  include ThemeScreenshotMarker

  fab!(:user) { Fabricate(:user, password: "supersecurepassword") }

  let(:cdp) { PageObjects::CDP.new }
  let(:login_page) { PageObjects::Pages::Login.new }

  before do
    SiteSetting.enable_local_logins_via_email = true
    SiteSetting.enable_local_logins_via_code = true
    Jobs.run_immediately!
    EmailToken.confirm(Fabricate(:email_token, user: user).token)
  end

  def fill_code(code)
    find(".d-otp-input").fill_in(with: code)
  end

  def latest_emailed_code(email)
    wait_for(timeout: 10) { ActionMailer::Base.deliveries.count != 0 }
    mail = ActionMailer::Base.deliveries.last
    expect(mail.to).to contain_exactly(email)
    mail.subject[/(\d{6})/, 1]
  end

  def start_code_login(email)
    visit("/login")
    expect(page).to have_css("#login-account-name")
    find("#one-time-code-link").click
    expect(page).to have_css(".code-login-form__email-step")
    screenshot_marker(label: "code-login-email-step")

    find(".code-login-form__email-step input[type='email']").fill_in(with: email)
    find(".code-login-form__continue").click
    expect(page).to have_css(".code-login-form__code-step")
    screenshot_marker(label: "code-login-code-step")
  end

  it "logs an existing user in without a password" do
    start_code_login(user.email)
    expect(page).to have_css(".code-login-form__resend[disabled]")

    fill_code(latest_emailed_code(user.email))

    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(User.find_by_email(user.email)).to eq(user)
  end

  it "lets the user enter the original code after going back and forward" do
    start_code_login(user.email)
    code = latest_emailed_code(user.email)

    page.go_back
    expect(page).to have_current_path("/login")
    expect(page).to have_text(I18n.t("js.login.header_title"))
    login_page.fill_username("other@example.com")

    page.go_forward
    expect(page).to have_current_path("/login?mode=code")
    expect(page).to have_text(user.email)
    expect(login_page).to have_resend_disabled

    fill_code(code)

    expect(login_page).to have_logged_in_user
  end

  it "lets the user enter the code when they go back and forward before it is sent" do
    login_page.open
    cdp.with_paused_request(%r{/session/login-code$}) do |request|
      login_page.start_code_request(user.email)
      request.wait

      page.execute_script("history.back()")
      expect(page).to have_text(I18n.t("js.login.header_title"))
      page.execute_script("history.forward()")
      expect(page).to have_text(I18n.t("js.code_login.login_title"))
      expect(login_page).to have_code_request_pending(user.email)
      request.resume
    end

    expect(page).to have_text(user.email)
    expect(login_page).to have_resend_disabled
    fill_code(latest_emailed_code(user.email))
    expect(login_page).to have_logged_in_user
  end

  it "waits for a pending password login before accepting the original code on Forward" do
    start_code_login(user.email)
    code = latest_emailed_code(user.email)
    page.go_back
    login_page.fill(username: "other@example.com", password: "wrong-password")

    cdp.with_paused_request(%r{/session$}) do |password_login|
      login_page.start_password_login
      password_login.wait

      page.execute_script("history.forward()")
      expect(page).to have_text(user.email)
      expect(login_page).to have_code_verification_pending
      expect(login_page).to have_code_input_disabled
      password_login.resume
    end

    page.driver.settled
    fill_code(code)
    expect(login_page).to have_logged_in_user
  end

  it "signs the user in even if they go back while the code is being verified" do
    start_code_login(user.email)

    cdp.with_paused_request(%r{/session/login-code/verify}) do |verification|
      login_page.start_code_verification(latest_emailed_code(user.email))
      verification.wait

      # The driver's go_back waits for all pending requests to finish.
      page.execute_script("history.back()")
      expect(page).to have_current_path("/login")
      expect(page).to have_text(I18n.t("js.login.header_title"))
      expect(login_page).to have_login_pending
      verification.resume
    end

    expect(page).to have_current_path("/")
    expect(login_page).to have_logged_in_user
  end

  it "blocks another sign-in after leaving and returning to login until verification finishes" do
    visit("/")
    login_page.open_from_header
    login_page.start_code_request(user.email)
    expect(login_page).to have_resend_disabled
    wrong_code = latest_emailed_code(user.email) == "000000" ? "000001" : "000000"

    cdp.with_paused_request(%r{/session/login-code/verify}) do |verification|
      login_page.start_code_verification(wrong_code)
      verification.wait

      page.execute_script("history.go(-2)")
      expect(login_page).to be_closed
      page.execute_script("history.forward()")
      expect(page).to have_current_path("/login")
      expect(login_page).to have_login_pending

      page.execute_script("history.forward()")
      expect(page).to have_current_path("/login?mode=code")
      expect(page).to have_field("email", with: "", readonly: true)
      verification.resume
    end

    expect(page).to have_field("email", with: "", readonly: false)
    expect(page).to have_no_text(I18n.t("email_login_code.invalid_code"))
  end

  it "lets the user switch addresses once a failed verification finishes" do
    start_code_login(user.email)
    wrong_code = latest_emailed_code(user.email) == "000000" ? "000001" : "000000"

    cdp.with_paused_request(%r{/session/login-code/verify}) do |verification|
      login_page.start_code_verification(wrong_code)
      verification.wait

      page.execute_script("history.back()")
      expect(login_page).to have_login_pending
      login_page.try_code_login_while_verifying("other@example.com")
      page.execute_script("history.forward()")
      expect(login_page).to have_code_verification_pending
      expect(page).to have_text(user.email)
      page.execute_script("history.back()")
      expect(login_page).to have_login_pending
      verification.resume
    end

    expect(page).to have_button(I18n.t("js.login.title"), disabled: false)
    login_page.open_code_login
    expect(page).to have_field("email", with: "other@example.com")
  end

  it "signs a new user in if they go back while their account is being created" do
    email = "new.person@example.com"
    start_code_login(email)
    fill_code(latest_emailed_code(email))

    cdp.with_paused_request(%r{/session/login-code/verify}) do |creation|
      login_page.start_account_creation("new-person")
      creation.wait

      page.execute_script("history.back()")
      expect(page).to have_text(I18n.t("js.login.header_title"))
      creation.resume
    end

    expect(page).to have_current_path("/")
    expect(login_page).to have_logged_in_user
  end

  it "shows the approval confirmation on Forward after going back during submission" do
    SiteSetting.must_approve_users = true
    email = "awaiting.approval@example.com"
    start_code_login(email)
    fill_code(latest_emailed_code(email))

    cdp.with_paused_request(%r{/session/login-code/verify}) do |submission|
      login_page.start_approval_request("awaiting-approval")
      submission.wait

      page.execute_script("history.back()")
      expect(page).to have_text(I18n.t("js.login.header_title"))
      submission.resume
    end

    page.driver.settled
    page.go_forward
    expect(page).to have_current_path("/login?mode=code")
    expect(page).to have_text(I18n.t("js.code_login.pending_approval_title"))
    expect(page).to have_text(I18n.t("js.code_login.pending_approval_instructions"))
    expect(page).to have_no_text(I18n.t("js.code_login.check_your_email"))

    visit("/signup")
    expect(page).to have_text(I18n.t("js.code_login.signup_email_instructions"))
  end

  it "shows an error for a wrong code, then accepts the correct one" do
    start_code_login(user.email)
    code = latest_emailed_code(user.email)
    wrong_code = code == "000000" ? "000001" : "000000"

    fill_code(wrong_code)
    expect(page).to have_css(
      ".code-login-form__error",
      text: I18n.t("email_login_code.invalid_code"),
    )
    screenshot_marker(label: "code-login-wrong-code")

    fill_code(code)
    expect(page).to have_css(".header-dropdown-toggle.current-user")
  end

  context "when the user has a second factor" do
    fab!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }

    it "prompts for the second factor before logging in" do
      start_code_login(user.email)
      fill_code(latest_emailed_code(user.email))

      expect(page).to have_css(".code-login-form__second-factor-step")
      screenshot_marker(label: "code-login-second-factor")

      find(".second-factor-token-input").fill_in(with: ROTP::TOTP.new(user_second_factor.data).now)
      find(".code-login-form__second-factor-step .code-login-form__verify").click

      expect(page).to have_css(".header-dropdown-toggle.current-user")
    end
  end

  it "defaults to password login and can opt into code login" do
    visit("/login")
    expect(page).to have_css("#login-account-name")
    expect(page).to have_no_css(".code-login-form")
    screenshot_marker(label: "code-login-password-form")

    find("#one-time-code-link").click
    expect(page).to have_current_path("/login?mode=code")
    expect(page).to have_css(".code-login-form__email-step")

    page.go_back
    expect(page).to have_current_path("/login")
    expect(page).to have_text(I18n.t("js.login.header_title"))
    login_page.click_login
    expect(page).to have_text(I18n.t("js.login.blank_username_or_password"))

    page.go_forward
    expect(page).to have_current_path("/login?mode=code")
    expect(page).to have_text(I18n.t("js.code_login.login_title"))
    expect(page).to have_no_text(I18n.t("js.login.blank_username_or_password"))

    find(".code-login-form__password-toggle").click
    expect(page).to have_current_path("/login")
    expect(page).to have_css("#login-account-name")

    find("#login-account-name").fill_in(with: user.username)
    find("#login-account-password").fill_in(with: "supersecurepassword")
    find("#login-button").click

    expect(page).to have_css(".header-dropdown-toggle.current-user")
  end

  context "with a required checkbox user field" do
    fab!(:user_field) do
      Fabricate(:user_field, name: "Terms", field_type: "confirm", required: true)
    end

    it "renders the checkbox at a usable size and lets it be toggled" do
      new_email = "new.person@example.com"

      visit("/login?mode=code")
      expect(page).to have_css(".code-login-form__email-step")

      find(".code-login-form__email-step input[type='email']").fill_in(with: new_email)
      find(".code-login-form__continue").click
      expect(page).to have_css(".code-login-form__code-step")

      fill_code(latest_emailed_code(new_email))

      expect(page).to have_css(".code-login-form__user-fields-step")
      screenshot_marker(label: "code-login-user-fields-step")

      checkbox = find(".user-field.confirm input[type='checkbox']")

      # Regression: the shared `.input-group input` rule stretches inputs to
      # `min-width: 250px; width: 100%`. Without the checkbox override applying
      # to `.login-fullpage`, the checkbox renders as a full-width bar. Assert it
      # stays small.
      expect(checkbox.evaluate_script("this.offsetWidth")).to be < 50

      checkbox.click
      expect(checkbox).to be_checked

      find(".code-login-form__user-fields-step .code-login-form__verify").click

      expect(page).to have_css(".code-login-form__signup-details-step")

      fill_in("code-login-username", with: "new-person")
      expect(page).to have_no_css(".code-login-form__continue-to-site[disabled]")
      find(".code-login-form__continue-to-site").click

      expect(page).to have_css(".header-dropdown-toggle.current-user")

      user = User.find_by_email(new_email)
      expect(user.custom_fields["user_field_#{user_field.id}"]).to eq("true")
    end
  end

  context "when the full name is optional at signup" do
    before { SiteSetting.full_name_requirement = "optional_at_signup" }

    it "offers the optional name field when choosing a username" do
      new_email = "new.person@example.com"

      visit("/login?mode=code")
      find(".code-login-form__email-step input[type='email']").fill_in(with: new_email)
      find(".code-login-form__continue").click
      expect(page).to have_css(".code-login-form__code-step")

      fill_code(latest_emailed_code(new_email))

      expect(page).to have_css(".code-login-form__signup-details-step")
      expect(page).to have_css(
        "label[for='code-login-name']",
        exact_text: I18n.t("js.user.name.title_optional"),
      )
      fill_in("code-login-username", with: "new-person")
      fill_in("code-login-name", with: "New Person")
      expect(page).to have_no_css(".code-login-form__continue-to-site[disabled]")
      find(".code-login-form__continue-to-site").click

      expect(page).to have_css(".header-dropdown-toggle.current-user")
      expect(User.find_by_email(new_email).name).to eq("New Person")
    end
  end

  context "when the setting is disabled" do
    before { SiteSetting.enable_local_logins_via_code = false }

    it "does not offer the code option" do
      visit("/login")

      expect(page).to have_css("#login-account-name")
      expect(page).to have_css("#email-login-link", visible: :all)
      expect(page).to have_no_css("#one-time-code-link", visible: :all)
    end
  end
end
