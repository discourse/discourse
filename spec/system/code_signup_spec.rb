# frozen_string_literal: true

describe "Sign up via email code" do
  include ThemeScreenshotMarker

  before do
    SiteSetting.enable_local_logins_via_email = true
    SiteSetting.enable_local_logins_via_code = true
    Jobs.run_immediately!
  end

  def open_code_signup
    visit("/signup")
    expect(page).to have_css(".code-login-form__email-step")
    expect(page).to have_no_css("#new-account-password")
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

  def submit_email(email)
    find(".code-login-form__email-step input[type='email']").fill_in(with: email)
    find(".code-login-form__continue").click
    expect(page).to have_css(".code-login-form__code-step")
  end

  def pick_username(name)
    fill_in("code-login-username", with: name)
    expect(page).to have_no_css(".code-login-form__continue-to-site[disabled]")
  end

  it "creates a passwordless account, picks a username, and logs in" do
    SiteSetting.enable_random_usernames = true

    open_code_signup
    expect(page).to have_css(".code-login-form__email-step")
    expect(page).to have_content(I18n.t("js.code_login.signup_title"))
    screenshot_marker(label: "code-signup-email-step")

    submit_email("new.person@example.com")
    screenshot_marker(label: "code-signup-code-step")

    fill_code(latest_emailed_code("new.person@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    screenshot_marker(label: "code-signup-complete-step")

    generated = find("#code-login-username").value
    expect(generated).to match(/\A[A-Z][a-z]+[A-Z][a-z]+\d+\z/)
    expect(page).to have_no_css(".code-login-form__continue-to-site[disabled]")

    find(".code-login-form__username-regen").click
    expect(page).to have_no_field("code-login-username", with: generated)

    pick_username("new-person")

    find(".code-login-form__continue-to-site").click

    expect(page).to have_css(".header-dropdown-toggle.current-user")

    user = User.find_by_email("new.person@example.com")
    expect(user).to be_active
    expect(user.username).to eq("new-person")
    expect(user.user_password).to be_nil
  end

  it "rolls a new random username on a login-required site" do
    SiteSetting.enable_random_usernames = true
    SiteSetting.login_required = true

    open_code_signup
    submit_email("new.person@example.com")
    fill_code(latest_emailed_code("new.person@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    generated = find("#code-login-username").value

    find(".code-login-form__username-regen").click

    expect(page).to have_no_field("code-login-username", with: generated)
    expect(page).to have_no_css(".dialog-container")
  end

  it "shows a single heading that is replaced as the flow advances" do
    open_code_signup

    expect(page).to have_css(".code-login-form__email-step")
    expect(page).to have_css(".login-welcome-header", count: 1)
    expect(page).to have_css(".login-title", text: I18n.t("js.code_login.signup_title"))
    expect(page).to have_no_css(".login-subheader")
    expect(page).to have_no_css(".code-login-form__title")
    expect(page).to have_css(
      ".code-login-form__instructions",
      text: I18n.t("js.code_login.signup_email_instructions"),
    )

    submit_email("new.person@example.com")

    expect(page).to have_css(".code-login-form__code-step")
    expect(page).to have_css(".login-welcome-header", count: 1)
    expect(page).to have_css(".login-title", text: I18n.t("js.code_login.check_your_email"))
    expect(page).to have_no_css(".code-login-form__title")

    fill_code(latest_emailed_code("new.person@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    expect(page).to have_css(".login-welcome-header", count: 1)
    expect(page).to have_css(".login-title", text: I18n.t("js.code_login.signup_details_title"))
    expect(page).to have_no_css(".code-login-form__title")
  end

  it "blocks continuing while the picked username is taken" do
    Fabricate(:user, username: "takenname")

    open_code_signup
    submit_email("new.person@example.com")
    fill_code(latest_emailed_code("new.person@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")

    fill_in("code-login-username", with: "takenname")
    expect(page).to have_css(".code-login-form__error", text: "username")
    expect(page).to have_css(".code-login-form__continue-to-site[disabled]")
  end

  it "prefills the username when email-based suggestions are enabled" do
    SiteSetting.use_email_for_username_and_name_suggestions = true

    open_code_signup
    submit_email("jane@example.com")
    fill_code(latest_emailed_code("jane@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    expect(find("#code-login-username").value).to eq("jane")
  end

  it "makes the user pick a username by default" do
    SiteSetting.use_email_for_username_and_name_suggestions = false

    open_code_signup
    submit_email("no.random@example.com")
    fill_code(latest_emailed_code("no.random@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    expect(page).to have_no_css(".code-login-form__username-regen")
    expect(find("#code-login-username").value).to eq("")
    expect(page).to have_css(".code-login-form__continue-to-site[disabled]")
    expect(page).to have_css(".code-login-form__avatar .d-icon-user")
    expect(page).to have_no_css(".code-login-form__avatar img")
    screenshot_marker(label: "deferred-signup-neutral-avatar")

    pick_username("no-random")
    expect(page).to have_css(".code-login-form__avatar img")
    expect(page).to have_no_css(".code-login-form__avatar .d-icon-user")
    find(".code-login-form__continue-to-site").click

    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(User.find_by_email("no.random@example.com").username).to eq("no-random")
  end

  it "shows username instructions when enabled" do
    SiteSetting.show_signup_form_username_instructions = true

    open_code_signup
    submit_email("instructions@example.com")
    fill_code(latest_emailed_code("instructions@example.com"))

    expect(page).to have_css(
      "#code-login-username-instructions",
      text: I18n.t("js.user.username.instructions"),
    )

    fill_in("code-login-username", with: "a b")
    expect(page).to have_css("#code-login-username-error", text: /\S/)
    expect(page).to have_no_css("#code-login-username-instructions")
  end

  it "lets the user choose their initial username when later changes are disabled" do
    SiteSetting.username_change_period = 0

    open_code_signup
    submit_email("locked.name@example.com")
    fill_code(latest_emailed_code("locked.name@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    pick_username("locked-name")

    find(".code-login-form__continue-to-site").click
    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(User.find_by_email("locked.name@example.com").username).to eq("locked-name")
  end

  it "stays logged out when the user leaves without choosing a username" do
    open_code_signup
    submit_email("abandoned.person@example.com")
    fill_code(latest_emailed_code("abandoned.person@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    expect(page).to have_css(".code-login-form__continue-to-site[disabled]")

    visit("/")

    expect(page).to have_no_css(".header-dropdown-toggle.current-user")
    expect(page).to have_css(".login-button")
  end

  it "previews a chosen avatar and applies it after creating the account" do
    User.set_callback(:create, :after, :ensure_in_trust_level_group)

    open_code_signup
    submit_email("avatar.person@example.com")
    fill_code(latest_emailed_code("avatar.person@example.com"))

    expect(page).to have_css(".code-login-form__signup-details-step")
    find(".code-login-form__avatar").click
    attach_file(
      "deferred-avatar-upload",
      File.absolute_path(file_from_fixtures("logo.jpg")),
      make_visible: true,
    )

    expect(page).to have_css(".avatar-choice--upload img[src^='blob:']")
    screenshot_marker(label: "deferred-signup-avatar-picker")
    find(".avatar-selector-modal .btn-primary").click

    expect(page).to have_css(".code-login-form__avatar img[src^='blob:']")
    pick_username("avatar-person")
    screenshot_marker(label: "deferred-signup-avatar-preview")
    find(".code-login-form__continue-to-site").click

    expect(page).to have_css(".header-dropdown-toggle.current-user img[src*='/user_avatar/']")
  ensure
    User.skip_callback(:create, :after, :ensure_in_trust_level_group)
  end
end
