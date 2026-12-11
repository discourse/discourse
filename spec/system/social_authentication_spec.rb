# frozen_string_literal: true

shared_context "with omniauth setup" do
  include OmniauthHelpers

  let(:login_page) { PageObjects::Pages::Login.new }
  let(:signup_page) { PageObjects::Pages::Signup.new }

  before { OmniAuth.config.test_mode = true }
end

shared_examples "social authentication scenarios" do
  include_context "with omniauth setup"

  context "when user does not exist" do
    context "with Facebook" do
      before { enable_auth_provider(:facebook) }
      after { reset_omniauth_config(:facebook) }

      it "fills the signup form" do
        mock_facebook_auth
        signup_page.open.click_social_button("facebook")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column

        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "with Google" do
      before { enable_auth_provider(:google_oauth2) }
      after { reset_omniauth_config(:google_oauth2) }

      it "fills the signup form" do
        mock_google_auth
        signup_page.open.click_social_button("google_oauth2")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column

        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end

      context "when the email is not verified" do
        it "needs to verify email" do
          mock_google_auth(verified: false)
          signup_page.open.click_social_button("google_oauth2")
          expect(signup_page).to be_open
          expect(signup_page).to have_no_password_input
          expect(signup_page).to have_valid_username
          expect(signup_page).to have_valid_email
          expect(signup_page).to have_no_right_side_column

          signup_page.click_create_account
          expect(page).to have_css(".account-created")
        end
      end
    end

    context "with Github" do
      before { enable_auth_provider(:github) }
      after { reset_omniauth_config(:github) }

      it "fills the signup form" do
        mock_github_auth
        signup_page.open.click_social_button("github")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column
        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end

      context "when the email is not verified" do
        it "needs to verify email" do
          mock_github_auth(verified: false)
          signup_page.open.click_social_button("github")
          expect(signup_page).to be_open
          expect(signup_page).to have_no_password_input
          expect(signup_page).to have_valid_username
          expect(signup_page).to have_valid_email
          expect(signup_page).to have_no_right_side_column
          signup_page.click_create_account
          expect(page).to have_css(".account-created")
        end
      end

      context "when Full Name is set to Required and auth overrides name" do
        before do
          SiteSetting.full_name_requirement = "required_at_signup"
          SiteSetting.auth_overrides_name = true
        end

        it "lets user input Name when no name is provided" do
          mock_github_auth(name: "")
          signup_page.open.click_social_button("github")
          expect(signup_page).to be_open
          expect(signup_page).to have_no_password_input
          expect(signup_page).to have_valid_username
          expect(signup_page).to have_valid_email
          expect(signup_page).to have_editable_name_input

          signup_page.fill_input("#new-account-name", "Test User")

          expect(signup_page).to have_no_right_side_column
          signup_page.click_create_account
          expect(page).to have_css(".header-dropdown-toggle.current-user")
        end

        it "works with a provided name" do
          mock_github_auth(name: "Some Name")
          signup_page.open.click_social_button("github")
          expect(signup_page).to be_open
          expect(signup_page).to have_no_password_input
          expect(signup_page).to have_valid_username
          expect(signup_page).to have_valid_email
          expect(signup_page).to have_disabled_name_input

          signup_page.click_create_account
          expect(page).to have_css(".header-dropdown-toggle.current-user")
        end
      end
    end

    context "with Twitter" do
      before { enable_auth_provider(:twitter) }
      after { reset_omniauth_config(:twitter) }

      it "asks for an email and requires verification when the provider does not supply one" do
        mock_twitter_auth
        signup_page.open.click_social_button("twitter")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        signup_page.fill_email(OmniauthHelpers::EMAIL)
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column
        signup_page.click_create_account
        expect(page).to have_css(".account-created")
      end
    end

    context "with Discord" do
      before { enable_auth_provider(:discord) }
      after { reset_omniauth_config(:discord) }

      it "fills the signup form" do
        mock_discord_auth
        signup_page.open.click_social_button("discord")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column
        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "with Linkedin" do
      before { enable_auth_provider(:linkedin_oidc) }

      after { reset_omniauth_config(:linkedin_oidc) }

      it "fills the signup form" do
        mock_linkedin_auth
        signup_page.open.click_social_button("linkedin_oidc")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column
        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    # These tests use Google, but they should be the same for all providers
    context "when opening the external auth from /login" do
      before { enable_auth_provider(:google_oauth2) }
      after { reset_omniauth_config(:google_oauth2) }

      it "fills the signup form" do
        mock_google_auth
        login_page.open.click_social_button("google_oauth2")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column
        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "when overriding local fields" do
      before do
        enable_auth_provider(:google_oauth2)
        SiteSetting.auth_overrides_name = true
        SiteSetting.auth_overrides_username = true
      end

      after { reset_omniauth_config(:google_oauth2) }

      it "fills the signup form and disables the inputs" do
        mock_google_auth
        signup_page.open.click_social_button("google_oauth2")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_disabled_username
        expect(signup_page).to have_disabled_email
        expect(signup_page).to have_disabled_name
        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "when skipping the signup form" do
      before do
        enable_auth_provider(:google_oauth2)
        SiteSetting.auth_skip_create_confirm = true
      end

      after { reset_omniauth_config(:google_oauth2) }

      it "creates the account directly" do
        mock_google_auth
        signup_page.open.click_social_button("google_oauth2")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end

      it "shows signup form when no username can be derived" do
        SiteSetting.use_email_for_username_and_name_suggestions = false
        mock_google_auth(name: "")
        signup_page.open.click_social_button("google_oauth2")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(page).to have_field("new-account-username", with: "")
      end
    end

    context "when there is only one external login method enabled" do
      before do
        enable_auth_provider(:google_oauth2)
        SiteSetting.enable_local_logins = false
      end

      after { reset_omniauth_config(:google_oauth2) }

      context "when login is required" do
        before { SiteSetting.login_required = true }

        it "automatically redirects when auth_immediately is enabled" do
          SiteSetting.auth_immediately = true
          mock_google_auth

          %w[/login /signup /].each do |path|
            visit path

            expect(signup_page).to be_open
            expect(signup_page).to have_no_password_input
            expect(signup_page).to have_valid_username
            expect(signup_page).to have_valid_email
          end

          signup_page.click_create_account
          expect(page).to have_css(".header-dropdown-toggle.current-user")
        end

        it "shows the login-required page when auth_immediately is disabled" do
          SiteSetting.auth_immediately = false
          mock_google_auth

          visit "/login"
          expect(signup_page).to be_open

          visit("/")
          expect(page).to have_css(".login-welcome")
          expect(page).to have_css(".site-logo")

          find(".login-welcome .login-button").click
          expect(signup_page).to be_open

          visit("/")
          find(".login-welcome .sign-up-button").click
          expect(signup_page).to be_open
          expect(signup_page).to have_no_password_input
          expect(signup_page).to have_valid_username
          expect(signup_page).to have_valid_email
          signup_page.click_create_account
          expect(page).to have_css(".header-dropdown-toggle.current-user")
        end

        it "automatically redirects when going to /signup" do
          SiteSetting.auth_immediately = false
          mock_google_auth

          visit("/signup")
          expect(signup_page).to be_open
          expect(signup_page).to have_no_password_input
          expect(signup_page).to have_valid_username
          expect(signup_page).to have_valid_email
          signup_page.click_create_account
          expect(page).to have_css(".header-dropdown-toggle.current-user")
        end

        it "automatically redirects when skipping the signup form" do
          SiteSetting.auth_skip_create_confirm = true
          SiteSetting.auth_immediately = true
          mock_google_auth

          visit "/login"
          expect(page).to have_css(".header-dropdown-toggle.current-user")
        end
      end

      it "automatically redirects when using the login button or the routes" do
        SiteSetting.auth_immediately = false
        mock_google_auth

        visit("/")
        find(".header-buttons .login-button").click
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email

        # These routes submit the OAuth form during boot. Wait for the callback's
        # document instead of running Capybara's boot check on the one it replaces.
        visit_auth_route = ->(path) do
          visit path
          find("#data-authentication", visible: :all)
        end

        visit_auth_route.call("/login")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email

        visit_auth_route.call("/signup")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email

        signup_page.click_create_account
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end

      it "redirects the user back to the last page they visited" do
        mock_google_auth

        category = Fabricate(:category)

        visit(category.url)

        find(".header-buttons .login-button").click

        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email

        signup_page.click_create_account

        expect(page).to have_css(".header-dropdown-toggle.current-user")
        expect(page).to have_current_path(category.url)
      end
    end
  end

  context "when user exists" do
    fab!(:user) do
      Fabricate(
        :user,
        email: OmniauthHelpers::EMAIL,
        username: OmniauthHelpers::USERNAME,
        password: "supersecurepassword",
      )
    end

    context "with Facebook" do
      before { enable_auth_provider(:facebook) }
      after { reset_omniauth_config(:facebook) }

      it "logs in user" do
        mock_facebook_auth
        signup_page.open.click_social_button("facebook")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end

      it "removes destination_url cookie if present after setting up redirect" do
        mock_facebook_auth
        category = Fabricate(:category)

        signup_page.open

        # Manually set the destination_url, as if it were set by a plugin
        page.driver.with_browser_page do |browser_page|
          browser_page.context.add_cookies(
            [{ url: browser_page.url, name: :destination_url, value: category.url }],
          )

          cookie_found =
            browser_page.context.cookies.any? { |cookie| cookie["name"] == "destination_url" }
          expect(cookie_found).not_to be_falsey
        end

        signup_page.click_social_button("facebook")
        expect(page).to have_current_path(category.url)

        # Ensure the destination_url cookie was removed after being used
        page.driver.with_browser_page do |browser_page|
          cookie_found =
            browser_page.context.cookies.any? { |cookie| cookie["name"] == "destination_url" }
          expect(cookie_found).to be_falsey
        end
      end

      context "with a suspended user" do
        before do
          user.suspended_till = 2.years.from_now
          user.suspended_at = Time.now
          user.save!
        end

        it "shows suspended message" do
          mock_facebook_auth
          signup_page.open.click_social_button("facebook")

          expect(page).to have_css(
            ".alert-error",
            text: I18n.t("login.suspended", date: I18n.l(user.suspended_till, format: :date_only)),
          )
        end
      end
    end

    context "with Google" do
      before { enable_auth_provider(:google_oauth2) }
      after { reset_omniauth_config(:google_oauth2) }

      it "logs in user" do
        mock_google_auth
        signup_page.open.click_social_button("google_oauth2")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end

      it "shows activation email message without stale controls when signing up with a normalized email alias and hide_email_address_taken is enabled" do
        SiteSetting.enable_local_logins_via_code = false
        SiteSetting.normalize_emails = true
        SiteSetting.hide_email_address_taken = true

        signup_page
          .open
          .fill_email("prior@example.com")
          .fill_username("prioruser")
          .fill_password("supersecurepassword")
        expect(signup_page).to have_valid_fields
        signup_page.click_create_account
        expect(page).to have_current_path("/u/account-created")
        expect(page).to have_css(".activation-controls")

        local_part, domain = user.email.split("@", 2)
        alias_email = "#{local_part}+something@#{domain}"
        mock_google_auth(email: alias_email)

        signup_page.open.click_social_button("google_oauth2")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column
        signup_page.click_create_account

        expect(page).to have_current_path("/u/account-created")
        expect(page).to have_content(
          Nokogiri::HTML5.fragment(I18n.t("login.activate_email", email: alias_email)).at("p").text,
        )
        expect(page).to have_no_content(I18n.t("login.active"))
        expect(page).to have_no_css(".activation-controls")
      end

      it "shows an alias error when signing up with a normalized email alias and hide_email_address_taken is disabled" do
        SiteSetting.normalize_emails = true
        SiteSetting.hide_email_address_taken = false

        local_part, domain = user.email.split("@", 2)
        alias_email = "#{local_part}+something@#{domain}"
        mock_google_auth(email: alias_email)

        signup_page.open.click_social_button("google_oauth2")
        expect(signup_page).to be_open
        expect(signup_page).to have_no_password_input
        expect(signup_page).to have_valid_username
        expect(signup_page).to have_valid_email
        expect(signup_page).to have_no_right_side_column
        signup_page.click_create_account

        expect(signup_page).to have_flash_message(
          User.new.errors.full_message(:email, I18n.t("user.email.alias_taken")),
        )
      end
    end

    context "with Github" do
      before { enable_auth_provider(:github) }
      after { reset_omniauth_config(:github) }

      it "logs in user" do
        mock_github_auth
        signup_page.open.click_social_button("github")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "with Twitter" do
      before { enable_auth_provider(:twitter) }
      after { reset_omniauth_config(:twitter) }

      it "logs in user" do
        UserAssociatedAccount.create!(
          provider_name: "twitter",
          user_id: user.id,
          provider_uid: OmniauthHelpers::UID,
        )

        mock_twitter_auth
        signup_page.open.click_social_button("twitter")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "with Discord" do
      before { enable_auth_provider(:discord) }
      after { reset_omniauth_config(:discord) }

      it "logs in user" do
        mock_discord_auth
        signup_page.open.click_social_button("discord")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end

    context "with Linkedin" do
      before { enable_auth_provider(:linkedin_oidc) }

      after { reset_omniauth_config(:linkedin_oidc) }

      it "logs in user" do
        mock_linkedin_auth
        signup_page.open.click_social_button("linkedin_oidc")
        expect(page).to have_css(".header-dropdown-toggle.current-user")
      end
    end
  end

  context "when the provider returns an error" do
    before { enable_auth_provider(:google_oauth2) }

    it "shows the unauthorized error message" do
      visit("/auth/failure?message=unauthorized")

      expect(page).to have_css(".alert-error", text: I18n.t("login.omniauth_error.unauthorized"))
    end

    it "shows the request_error message" do
      visit("/auth/failure?message=request_error")

      expect(page).to have_css(".alert-error", text: I18n.t("login.omniauth_error.request_error"))
    end
  end
end

describe "Social authentication" do
  before { SiteSetting.full_name_requirement = "optional_at_signup" }

  context "when desktop" do
    include_examples "social authentication scenarios"
  end

  context "when mobile", mobile: true do
    include_examples "social authentication scenarios"
  end
end
