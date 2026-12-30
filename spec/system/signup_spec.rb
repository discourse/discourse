# frozen_string_literal: true

describe "Signup" do
  let(:signup_page) { PageObjects::Pages::Signup.new }
  let(:login_page) { PageObjects::Pages::Login.new }
  let(:invite_form) { PageObjects::Pages::InviteForm.new }
  let(:activate_account) { PageObjects::Pages::ActivateAccount.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:email) { "iceking@adventuretime.ooo" }
  let(:topic) { Fabricate(:topic, title: "Super cool topic") }

  # These cover the password signup form. The code-based form replaces it when
  # enable_local_logins_via_code is on, and has its own spec.
  before { SiteSetting.enable_local_logins_via_code = false }

  context "when anyone can create an account" do
    before { Jobs.run_immediately! }

    it "can sign up, activate the account, and access 2FA preferences" do
      signup_page.open.fill_email(email).fill_username("john").fill_password("supersecurepassword")
      expect(signup_page).to have_valid_fields

      screenshot_marker(label: "signup")

      signup_page.click_create_account
      expect(page).to have_current_path("/u/account-created")

      mail = ActionMailer::Base.deliveries.first
      expect(mail.to).to contain_exactly(email)
      activation_link = mail.body.to_s[%r{/u/activate-account/\S+}]

      visit activation_link

      screenshot_marker(label: "signup-activation")

      activate_account.click_activate_account
      activate_account.click_continue

      expect(page).to have_current_path("/")
      expect(page).to have_css(".header-dropdown-toggle.current-user")

      visit "/u/john/preferences/security"

      find(".btn-second-factor").click

      expect(page).to have_css(".user-preferences.second-factor")
    end

    it "redirects to the topic the user was invited to after activating account" do
      invite = Fabricate(:invite)
      TopicInvite.create!(invite: invite, topic: topic)

      invite_form.open(invite.invite_key)

      invite_form.fill_username("john")
      invite_form.fill_password("supersecurepassword")

      expect(invite_form).to have_valid_fields

      invite_form.click_create_account
      expect(invite_form).to have_successful_message

      mail = ActionMailer::Base.deliveries.first
      expect(mail.to).to contain_exactly(invite.email)
      activation_link = mail.body.to_s[%r{/u/activate-account/\S+}]

      visit activation_link

      activate_account.click_activate_account

      expect(page).to have_current_path("/t/#{topic.slug}/#{topic.id}")
    end

    it "redirects to a new-topic after signin and keeps the query" do
      category = Fabricate(:category)
      SiteSetting.create_topic_allowed_groups = "0"

      visit "/new-topic?category_id=#{category.id}"
      login_page.open_signup
      signup_page
        .fill_email("johndoe@awesomeemail.com")
        .fill_username("john11122")
        .fill_password("supersecurepassword")

      expect(signup_page).to have_valid_fields

      signup_page.click_create_account

      expect(page).to have_current_path("/u/account-created")

      mail = ActionMailer::Base.deliveries.first
      activation_link = mail.body.to_s[%r{/u/activate-account/\S+}]

      visit activation_link

      activate_account.click_activate_account

      expect(page).to have_current_path("/c/#{category.id}")
      expect(composer).to be_opened
    end

    it "validates password, blocked email domain, and normalized email alias" do
      Fabricate(:user, email: "johndoe@existing.org")
      SiteSetting.hide_email_address_taken = false
      SiteSetting.blocked_email_domains = "example.com"
      SiteSetting.normalize_emails = true

      signup_page
        .open
        .fill_email("blocked@example.com")
        .fill_username("john")
        .fill_password("supersecurepassword")
      expect(signup_page).to have_valid_username
      expect(signup_page).to have_valid_password
      expect(signup_page).to have_content(I18n.t("user.email.not_allowed"))

      signup_page.fill_email("johndoe+something@existing.org").fill_username("johnalias")
      expect(signup_page).to have_valid_username
      expect(signup_page).to have_valid_password
      expect(signup_page).to have_content(
        User.new.errors.full_message(:email, I18n.t("user.email.alias_taken")),
      )

      signup_page.fill_email(email).fill_username("john").fill_password("0123456789")
      expect(signup_page).to have_valid_fields

      signup_page.click_create_account
      expect(signup_page).to have_content(
        I18n.t("activerecord.errors.models.user_password.attributes.password.common"),
      )
    end

    context "with invite code" do
      before { SiteSetting.invite_code = "cupcake" }

      it "rejects an invalid code and accepts signup with a valid code" do
        signup_page
          .open
          .fill_email(email)
          .fill_username("john")
          .fill_password("supersecurepassword")
          .fill_code("pudding")
        expect(signup_page).to have_valid_fields

        signup_page.click_create_account
        expect(signup_page).to have_content(I18n.t("login.wrong_invite_code"))
        expect(signup_page).to have_no_css(".account-created")

        signup_page.fill_code("cupcake")
        expect(signup_page).to have_valid_fields

        signup_page.click_create_account
        expect(page).to have_current_path("/u/account-created")
      end
    end

    context "when there are required user fields" do
      fab!(:occupation) do
        Fabricate(
          :user_field,
          name: "Occupation",
          requirement: "on_signup",
          description: "What you do for work",
        )
      end

      it "hides non-signup fields, validates required fields, and accepts signup once filled" do
        user_field_dropdown = Fabricate(:user_field_dropdown)
        Fabricate(:user_field, name: "test", show_on_signup: false)

        signup_page.open
        expect(signup_page).to be_open
        expect(signup_page).to have_no_css(".user-field-test")
        expect(signup_page).to have_content(occupation.description)

        signup_page.click_create_account
        expect(signup_page).to have_content(
          I18n.t("js.user_fields.required", name: occupation.name),
        )
        expect(signup_page).to have_content(
          I18n.t("js.user_fields.required_select", name: user_field_dropdown.name),
        )
        expect(signup_page).to have_no_css(".account-created")

        user_field_dropdown.destroy!

        signup_page
          .open
          .fill_email(email)
          .fill_username("john")
          .fill_password("supersecurepassword")
        signup_page.click_create_account
        expect(signup_page).to have_content(
          I18n.t("js.user_fields.required", name: occupation.name),
        )
        expect(signup_page).to have_no_css(".account-created")
        expect(signup_page).to have_css(".tip.bad", text: 'Please enter a value for "Occupation"')

        signup_page.fill_custom_field(occupation.name, "Jedi")
        expect(signup_page).to have_valid_fields
        signup_page.click_create_account
        expect(page).to have_current_path("/u/account-created")
      end
    end

    context "when user requires approval" do
      before do
        SiteSetting.must_approve_users = true
        SiteSetting.auto_approve_email_domains = "awesomeemail.com"
      end

      it "can signup but cannot login until approval" do
        signup_page
          .open
          .fill_email(email)
          .fill_username("john")
          .fill_password("supersecurepassword")
        expect(signup_page).to have_valid_fields
        signup_page.click_create_account

        expect(page).to have_current_path("/u/account-created")

        click_logo
        expect(page).to have_current_path("/")
        login_page.open_from_header
        login_page.fill_username("john")
        login_page.fill_password("supersecurepassword")
        login_page.click_login
        expect(login_page).to have_content(I18n.t("login.not_approved"))

        user = User.find_by(username: "john")
        user.update!(approved: true)
        EmailToken.confirm(Fabricate(:email_token, user: user).token, keep_password: true)

        login_page.click_login

        expect(page).to have_current_path("/")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end

      it "can login directly when using an auto approved email" do
        signup_page
          .open
          .fill_email("johndoe@awesomeemail.com")
          .fill_username("john")
          .fill_password("supersecurepassword")

        expect(signup_page).to have_valid_fields

        signup_page.click_create_account

        expect(page).to have_current_path("/u/account-created")

        user = User.find_by(username: "john")
        EmailToken.confirm(Fabricate(:email_token, user:).token, keep_password: true)
        click_logo
        expect(page).to have_current_path("/")
        login_page.open_from_header
        login_page.fill_username("john").fill_password("supersecurepassword").click_login

        expect(page).to have_current_path("/")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "when site has subfolder install" do
      before { set_subfolder "/discuss" }

      it "can signup and activate account" do
        visit("/discuss/signup")
        signup_page.fill_email(email).fill_username("john").fill_password("supersecurepassword")
        expect(signup_page).to have_valid_fields

        signup_page.click_create_account
        expect(page).to have_current_path("/discuss/u/account-created")

        mail = ActionMailer::Base.deliveries.first
        expect(mail.to).to contain_exactly(email)
        activation_link = mail.body.to_s[%r{\S+/u/activate-account/\S+}]

        visit activation_link

        activate_account.click_activate_account
        activate_account.click_continue

        expect(page).to have_current_path("/discuss/")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end
  end

  it "renders the invites page, blocks direct signup when invite only, and allows signup via invite link" do
    inviter = Fabricate(:user)
    invite = Fabricate(:invite, invited_by: inviter)
    Fabricate(:user_field, name: "test", show_on_signup: false)

    visit "/invites/#{invite.invite_key}?t=#{invite.email_token}"

    expect(page).to have_css(".invited-by .user-info[data-username='#{inviter.username}']")
    expect(page).to have_no_css(".user-field-test")
    find(".invitation-cta__sign-in").click
    expect(page).to have_css("#login-form")
    page.go_back
    expect(page).to have_css(".invited-by .user-info[data-username='#{inviter.username}']")

    SiteSetting.invite_only = true

    signup_page.open
    expect(signup_page).to be_closed
    expect(page).to have_no_css(".sign-up-button")

    login_page.open_from_header
    expect(login_page).to have_no_css("#new-account-link")

    visit "/invites/#{invite.invite_key}?t=#{invite.email_token}"

    invite_form.fill_password("supersecurepassword")
    invite_form.fill_username("johndoe")
    expect(invite_form).to have_valid_username
    expect(invite_form).to have_valid_password
    invite_form.click_create_account

    expect(page).to have_current_path("/")
    expect(page).to have_css(".header-dropdown-toggle.current-user")
  end

  describe "full name field" do
    it "displays or hides the name field according to full_name_requirement and enable_names" do
      SiteSetting.full_name_requirement = "optional_at_signup"
      SiteSetting.login_required = true
      signup_page.open
      expect(signup_page).to have_name_input

      SiteSetting.login_required = false
      SiteSetting.enable_names = false
      signup_page.open
      expect(signup_page).to have_name_input

      SiteSetting.full_name_requirement = "hidden_at_signup"
      SiteSetting.enable_names = true
      signup_page.open
      expect(signup_page).to have_no_name_input

      SiteSetting.full_name_requirement = "required_at_signup"
      signup_page.open
      expect(signup_page).to have_name_input

      SiteSetting.enable_names = false
      signup_page.open
      expect(signup_page).to have_name_input
    end
  end
end
