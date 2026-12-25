# frozen_string_literal: true

require "rotp"

describe "Login" do
  let(:login_form) { PageObjects::Pages::Login.new }
  let(:activate_account) { PageObjects::Pages::ActivateAccount.new }
  let(:user_preferences_security_page) { PageObjects::Pages::UserPreferencesSecurity.new }
  fab!(:user) { Fabricate(:user, username: "john", password: "supersecurepassword") }
  fab!(:category)
  fab!(:topic) { Fabricate(:topic, user: user, category: category) }
  fab!(:topic2) { Fabricate(:topic, user: user) }
  fab!(:admin) { Fabricate(:admin, username: "admin", password: "supersecurepassword") }
  let(:user_menu) { PageObjects::Components::UserMenu.new }

  before do
    SiteSetting.enable_local_logins_via_code = false
    SiteSetting.hide_email_address_taken = false
    Jobs.run_immediately!
  end

  def wait_for_email_link(user, type)
    wait_for(timeout: 5) { ActionMailer::Base.deliveries.count != 0 }
    mail = ActionMailer::Base.deliveries.last
    expect(mail.to).to contain_exactly(user.email)
    if type == :reset_password
      mail.body.to_s[%r{/u/password-reset/\S+}]
    elsif type == :activation
      mail.body.to_s[%r{/u/activate-account/\S+}]
    elsif type == :email_login
      mail.body.to_s[%r{/session/email-login/\S+}]
    end
  end

  context "with username and password" do
    it "can login" do
      EmailToken.confirm(Fabricate(:email_token, user: user).token)

      login_form.open.fill(username: "john", password: "supersecurepassword").click_login
      expect(page).to have_css(".header-dropdown-toggle.current-user")
    end

    it "can login with redirect" do
      EmailToken.confirm(Fabricate(:email_token, user: user).token)

      login_form
        .open_with_redirect("/about")
        .fill(username: "john", password: "supersecurepassword")
        .click_login
      expect(page).to have_current_path("/about")
    end

    it "can login and activate account" do
      login_form.open.fill(username: "john", password: "supersecurepassword").click_login
      expect(page).to have_css(".not-activated-modal")
      login_form.click(".activation-controls button.resend")

      activation_link = wait_for_email_link(user, :activation)
      visit activation_link

      activate_account.click_activate_account
      activate_account.click_continue

      expect(page).to have_current_path("/")
      expect(page).to have_css(".header-dropdown-toggle.current-user")
    end

    it "redirects to the wizard after activating account" do
      login_form.open.fill(username: "admin", password: "supersecurepassword").click_login
      expect(page).to have_css(".not-activated-modal")
      login_form.click(".activation-controls button.resend")

      activation_link = wait_for_email_link(admin, :activation)
      visit activation_link

      activate_account.click_activate_account
      expect(page).to have_current_path(%r{/wizard})
    end

    it "shows error when when activation link is invalid" do
      login_form.open.fill(username: "john", password: "supersecurepassword").click_login
      expect(page).to have_css(".not-activated-modal")

      visit "/u/activate-account/123abc"

      activate_account.click_activate_account
      expect(activate_account).to have_error
    end

    it "displays the right message when user's email has been marked as expired" do
      password = "myawesomepassword"
      user.update!(password:)
      UserPasswordExpirer.expire_user_password(user)

      login_form.open.fill(username: user.username, password:).click_login

      expect(find(".alert-error")).to have_content(
        I18n.t("js.login.password_expired", reset_url: "/password-reset").gsub(/<.*?>/, ""),
      )

      find(".alert-error a").click

      # TODO: prefill username when fullpage
      if find("#username-or-email").value.blank?
        find("#username-or-email").fill_in(with: user.username)
      end

      find("button.forgot-password-reset").click

      reset_password_link = wait_for_email_link(user, :reset_password)
      expect(reset_password_link).to be_present
    end
  end

  context "with login link" do
    # The email login link is replaced by the code login flow when
    # enable_local_logins_via_code is on, which has its own spec.
    before { SiteSetting.enable_local_logins_via_code = false }

    it "can login" do
      login_form.open.fill_username("john").email_login_link

      login_link = wait_for_email_link(user, :email_login)
      visit login_link

      find(".email-login-form .btn-primary").click
      expect(page).to have_css(".header-dropdown-toggle.current-user")
    end
  end

  context "when login is required" do
    before { SiteSetting.login_required = true }

    it "keeps topics private until the user logs in" do
      visit "/"

      screenshot_marker(label: "login-required")
      expect(page).to have_css(".login-welcome")
      expect(page).to have_css(".site-logo")
      expect(page.body).not_to include(topic.title)
      expect(page.body).not_to include(topic2.title)

      find(".login-welcome .login-button").click

      screenshot_marker(label: "login-form")

      EmailToken.confirm(Fabricate(:email_token, user: user).token)
      login_form.fill(username: "john", password: "supersecurepassword").click_login
      expect(page).to have_css(".header-dropdown-toggle.current-user")
    end

    it "redirects to a PM after login" do
      EmailToken.confirm(Fabricate(:email_token, user: user).token)

      group = Fabricate(:group, publish_read_state: true)
      Fabricate(:group_user, group: group, user: user)
      pm = Fabricate(:private_message_topic, allowed_groups: [group])
      Fabricate(:post, topic: pm, user: user, reads: 2, created_at: 1.day.ago)
      Fabricate(:group_private_message_topic, user: user, recipient_group: group)

      visit "/t/#{pm.id}"
      login_form.fill(username: "john", password: "supersecurepassword").click_login

      expect(page).to have_css(".header-dropdown-toggle.current-user")
      expect(page).to have_css("#topic-title")
      expect(page).to have_css(".private_message")
    end

    it "redirects to a route with a query parameters after login and keeps the query parameters" do
      EmailToken.confirm(Fabricate(:email_token, user: user).token)

      category = Fabricate(:category)

      visit "/new-topic?category_id=#{category.id}"
      login_form.fill(username: "john", password: "supersecurepassword").click_login

      expect(page).to have_current_path("/new-topic?category_id=#{category.id}")
    end

    it "does not leak category metadata if homepage is /categories" do
      SiteSetting.top_menu = "categories|latest|new|top"
      visit "/"

      expect(page).to have_css(".login-welcome")

      expect(page.body).not_to include(category.name)
    end
  end
end

RSpec.describe "System test sign-in navigation" do
  fab!(:user)
  fab!(:admin)
  fab!(:inactive) { Fabricate(:user, active: false) }

  def sign_in_path(user)
    "/session/#{user.encoded_username}/become.json?redirect=false"
  end

  it "uses the app response, updates the browser session and adds an entry to history" do
    visit "/about"
    sign_in(user)

    expect(page).to have_current_path(sign_in_path(user))
    expect(page.status_code).to eq(200)
    expect(page).to have_text("Signed in to #{user.username} successfully")

    page.go_back
    expect(page).to have_current_path("/about")
    expect(page).to have_css("#main.ember-application")

    visit "/"
    expect(
      page.evaluate_script("require('discourse/models/user').default.current().username"),
    ).to eq(user.username)

    sign_in(admin)
    visit "/"
    expect(
      page.evaluate_script("require('discourse/models/user').default.current().username"),
    ).to eq(admin.username)
  end

  it "reports a failed sign-in as such, despite the page still navigating" do
    expect { sign_in(inactive) }.to raise_error(
      RSpec::Expectations::ExpectationNotMetError,
      /is not active/,
    )

    expect(page).to have_current_path(sign_in_path(inactive))
    expect(page.status_code).to eq(403)
    expect(page).to have_text("User #{inactive.username} is not active")
  end

  it "handles a URL-encoded username without changing the real document" do
    SiteSetting.external_system_avatars_url = "https://avatars.example.com/{username}.png"
    SiteSetting.unicode_usernames = true
    unicode_user = Fabricate(:user, username: "mañana")

    sign_in(unicode_user)

    expect(page).to have_current_path(sign_in_path(unicode_user))
    expect(page).to have_text("Signed in to mañana successfully")
  end

  it "keeps the normal Ember check on a visit that redirects" do
    visit "/session/#{user.encoded_username}/become.json"

    expect(page).to have_current_path("/")
    expect(page).to have_css("#main.ember-application")
  end
end
