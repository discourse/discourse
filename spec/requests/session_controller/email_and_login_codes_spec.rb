# frozen_string_literal: true

require "rotp"

RSpec.describe SessionController do
  let(:user) { Fabricate(:user) }
  let(:email_token) { Fabricate(:email_token, user: user) }

  fab!(:admin)
  let(:admin_email_token) { Fabricate(:email_token, user: admin) }

  before { SiteSetting.hide_email_address_taken = false }

  describe "#email_login_info" do
    let(:email_token) do
      Fabricate(:email_token, user: user, scope: EmailToken.scopes[:email_login])
    end

    before { SiteSetting.enable_local_logins_via_email = true }

    it "explains password removal only for an unverified registration" do
      user.update!(active: false)

      get "/session/email-login/#{email_token.token}.json"

      expect(response.parsed_body["password_removal_required"]).to eq(true)
      expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
      expect(user).not_to be_active
      expect(email_token.reload).not_to be_confirmed
      expect(session[:current_user_id]).to be_nil

      user.update!(active: true)
      get "/session/email-login/#{email_token.token}.json"
      expect(response.parsed_body).not_to have_key("password_removal_required")
    end

    context "when local logins via email disabled" do
      before { SiteSetting.enable_local_logins_via_email = false }

      it "only works for admins" do
        get "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(403)

        user.update(admin: true)
        get "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
      end
    end

    context "when SSO enabled" do
      before do
        SiteSetting.discourse_connect_url = "https://www.example.com/sso"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true
      end

      it "only works for admins" do
        get "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(403)

        user.update(admin: true)
        get "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
      end
    end

    context "with missing token" do
      it "returns the right response" do
        get "/session/email-login"
        expect(response.status).to eq(404)
      end
    end

    context "with valid token" do
      it "returns information" do
        get "/session/email-login/#{email_token.token}.json"

        expect(response.parsed_body["can_login"]).to eq(true)
        expect(response.parsed_body["second_factor_required"]).to eq(nil)

        # Does not log in the user
        expect(session[:current_user_id]).to be_nil
      end

      it "fails when local logins via email is disabled" do
        SiteSetting.enable_local_logins_via_email = false

        get "/session/email-login/#{email_token.token}.json"

        expect(response.status).to eq(403)
      end

      it "fails when local logins is disabled" do
        SiteSetting.enable_local_logins = false

        get "/session/email-login/#{email_token.token}.json"

        expect(response.status).to eq(403)
      end

      it "offers the recovery code when it is the only remaining factor" do
        Fabricate(:user_second_factor_backup, user:)
        get "/session/email-login/#{email_token.token}.json"
        expect(response.parsed_body).to include(
          "second_factor_required" => true,
          "backup_codes_enabled" => true,
          "totp_enabled" => false,
        )
        expect(user.user_auth_tokens).to be_empty
      end

      context "when user has 2-factor logins" do
        let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }
        let!(:user_second_factor_backup) { Fabricate(:user_second_factor_backup, user: user) }

        it "includes that information in the response" do
          get "/session/email-login/#{email_token.token}.json"

          response_body_parsed = response.parsed_body
          expect(response_body_parsed["can_login"]).to eq(true)
          expect(response_body_parsed["second_factor_required"]).to eq(true)
          expect(response_body_parsed["backup_codes_enabled"]).to eq(true)
          expect(response_body_parsed["totp_enabled"]).to eq(true)
        end
      end

      context "when user has security key enabled" do
        let!(:user_security_key) { Fabricate(:user_security_key, user: user) }

        it "includes that information in the response" do
          get "/session/email-login/#{email_token.token}.json"

          response_body_parsed = response.parsed_body
          expect(response_body_parsed["can_login"]).to eq(true)
          expect(response_body_parsed["security_key_required"]).to eq(true)
          expect(response_body_parsed["second_factor_required"]).to eq(nil)
          expect(response_body_parsed["backup_codes_enabled"]).to eq(nil)
          expect(response_body_parsed["allowed_credential_ids"]).to eq(
            [user_security_key.credential_id],
          )
          expect(response_body_parsed["challenge"]).to eq(
            DiscourseWebauthn.challenge(user, request.server_session),
          )
          expect(DiscourseWebauthn.rp_id).to eq("localhost")
        end
      end
    end
  end

  describe "#email_login" do
    let(:email_token) { Fabricate(:email_token, user:, scope: EmailToken.scopes[:email_login]) }

    before { SiteSetting.enable_local_logins_via_email = true }

    context "when in readonly mode" do
      before { Discourse.enable_readonly_mode }

      it "allows admins to login" do
        user.update!(admin: true)
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to eq(user.id)
      end

      it "does not allow moderators to login" do
        user.update!(moderator: true)
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(503)
        expect(session[:current_user_id]).to eq(nil)
      end

      it "does not allow regular users to login" do
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(503)
        expect(session[:current_user_id]).to eq(nil)
      end
    end

    context "when in staff writes only mode" do
      before { Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY) }

      it "allows admins to login" do
        user.update!(admin: true)
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to eq(user.id)
      end

      it "allows moderators to login" do
        user.update!(moderator: true)
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to eq(user.id)
      end

      it "does not allow regular users to login" do
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(503)
        expect(session[:current_user_id]).to eq(nil)
      end
    end

    context "when local logins via email disabled" do
      before { SiteSetting.enable_local_logins_via_email = false }

      it "only works for admins" do
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(403)

        user.update(admin: true)
        post "/session/email-login/#{email_token.token}.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        expect(session[:current_user_id]).to eq(user.id)
      end
    end

    context "with missing token" do
      it "returns the right response" do
        post "/session/email-login"
        expect(response.status).to eq(404)
      end
    end

    context "with invalid token" do
      it "returns the right response" do
        post "/session/email-login/adasdad.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("email_login.invalid_token", base_url: Discourse.base_url),
        )
      end

      context "when token has expired" do
        it "returns the expired-token error" do
          email_token.update!(created_at: 999.years.ago)

          post "/session/email-login/#{email_token.token}.json"

          expect(response.status).to eq(200)

          expect(response.parsed_body["error"]).to eq(
            I18n.t("email_login.invalid_token", base_url: Discourse.base_url),
          )
        end
      end
    end

    context "with valid token" do
      it "prevents a pre-registrant from signing in after the email owner verifies their address" do
        get "/session/hp.json"
        signup_challenge = response.parsed_body
        post "/users.json",
             params: {
               email: "email-owner@example.com",
               username: "preregistered-owner",
               password: "attacker-chosen-password",
               password_confirmation: signup_challenge["value"],
               challenge: signup_challenge["challenge"].reverse,
             }
        expect(response.parsed_body["success"]).to eq(true)
        preregistered = User.find_by_email("email-owner@example.com")
        expect(preregistered).not_to be_active

        post "/session.json",
             params: {
               login: preregistered.username,
               password: "attacker-chosen-password",
             }
        expect(session[:current_user_id]).to be_nil

        token = Fabricate(:email_token, user: preregistered, scope: EmailToken.scopes[:email_login])
        post "/session/email-login/#{token.token}.json"
        expect(session[:current_user_id]).to eq(preregistered.id)
        expect(response.parsed_body["redirect_url"]).to be_nil
        expect(response.cookies).not_to have_key("unverified_password_removed")

        private_topic = Fabricate(:private_message_topic, user: admin, recipient: preregistered)
        private_post =
          Fabricate(:post, topic: private_topic, user: admin, raw: "Private message for 猫")
        get "/t/#{private_topic.id}.json"
        expect(response.parsed_body.dig("post_stream", "posts", 0, "cooked")).to eq(
          private_post.cooked,
        )

        attacker = ActionDispatch::Integration::Session.new(Rails.application)
        attacker.post "/session.json",
                      params: {
                        login: preregistered.username,
                        password: "attacker-chosen-password",
                      }
        expect(attacker.response.parsed_body["error"]).to be_present
        attacker.get "/session/current.json"
        expect(attacker.response.status).to eq(404)
        attacker.get "/t/#{private_topic.id}.json"
        expect(attacker.response.status).to eq(404)
        expect(attacker.response.body).not_to include(private_post.cooked)
      end

      it "preserves the password of a verified account that was later deactivated" do
        user.activate
        user.deactivate(Discourse.system_user)
        post "/session/email-login/#{email_token.token}.json"
        expect(session[:current_user_id]).to eq(user.id)
        expect(response.parsed_body["redirect_url"]).to be_nil
        expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
      end

      it "preserves a previously verified password after an email change and admin deactivation" do
        user.activate
        user.update_last_seen!(Time.zone.now, force: true)
        user.update!(email: "changed-email@example.com")
        user.deactivate(Discourse.system_user)

        post "/session/email-login/#{email_token.token}.json"

        expect(session[:current_user_id]).to eq(user.id)
        expect(response.parsed_body["redirect_url"]).to be_nil
        expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
      end

      it "removes the earlier password before approval and lets the approved owner sign in by email" do
        SiteSetting.must_approve_users = true
        user.update!(active: false, approved: false)
        post "/session/email-login/#{email_token.token}.json"

        expect(response.parsed_body["error"]).to eq(I18n.t("login.not_approved"))
        expect(user.reload).not_to have_password

        user.update!(approved: true)
        next_token = Fabricate(:email_token, user:, scope: EmailToken.scopes[:email_login])
        post "/session/email-login/#{next_token.token}.json"

        expect(session[:current_user_id]).to eq(user.id)
      end

      it "returns success and grants fresh login session trust" do
        freeze_time
        post "/session/email-login/#{email_token.token}.json"

        expect(response.parsed_body["success"]).to eq("OK")
        expect(session[:current_user_id]).to eq(user.id)

        get "/u/trusted-session.json"
        expect(response.parsed_body["success"]).to eq("OK")

        freeze_time 6.minutes.from_now
        get "/u/trusted-session.json"
        expect(response.parsed_body["failed"]).to eq("FAILED")
      end

      it "logs in a user with a passkey and no 2FA when default second_factor_method is submitted" do
        Fabricate(:passkey_with_random_credential, user: user)

        post "/session/email-login/#{email_token.token}.json",
             params: {
               second_factor_method: UserSecondFactor.methods[:totp],
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(session[:current_user_id]).to eq(user.id)
      end

      it "fails when local logins via email is disabled" do
        SiteSetting.enable_local_logins_via_email = false

        post "/session/email-login/#{email_token.token}.json"

        expect(response.status).to eq(403)
        expect(session[:current_user_id]).to eq(nil)
      end

      it "fails when local logins is disabled" do
        SiteSetting.enable_local_logins = false

        post "/session/email-login/#{email_token.token}.json"

        expect(response.status).to eq(403)
        expect(session[:current_user_id]).to eq(nil)
      end

      it "doesn't log in the user when not approved" do
        SiteSetting.must_approve_users = true

        post "/session/email-login/#{email_token.token}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(I18n.t("login.not_approved"))
        expect(session[:current_user_id]).to eq(nil)
      end

      context "when admin IP address is not valid" do
        before do
          Fabricate(
            :screened_ip_address,
            ip_address: "111.111.11.11",
            action_type: ScreenedIpAddress.actions[:allow_admin],
          )

          SiteSetting.use_admin_ip_allowlist = true
          user.update!(admin: true)
        end

        it "returns the right response" do
          post "/session/email-login/#{email_token.token}.json"

          expect(response.status).to eq(200)

          expect(response.parsed_body["error"]).to eq(
            I18n.t("login.admin_not_allowed_from_ip_address", username: user.username),
          )
          expect(session[:current_user_id]).to eq(nil)
        end
      end

      context "when IP address is blocked" do
        let(:permitted_ip_address) { "111.234.23.11" }

        before do
          Fabricate(
            :screened_ip_address,
            ip_address: permitted_ip_address,
            action_type: ScreenedIpAddress.actions[:block],
          )
        end

        it "returns the right response" do
          ActionDispatch::Request.any_instance.stubs(:remote_ip).returns(permitted_ip_address)

          post "/session/email-login/#{email_token.token}.json"

          expect(response.status).to eq(200)

          expect(response.parsed_body["error"]).to eq(
            I18n.t("login.not_allowed_from_ip_address", username: user.username),
          )
          expect(session[:current_user_id]).to eq(nil)
        end
      end

      context "when timezone param is provided" do
        let(:user) { Fabricate(:user, timezone: nil) }

        it "sets the user_option timezone for the user" do
          post "/session/email-login/#{email_token.token}.json",
               params: {
                 timezone: "Australia/Melbourne",
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          expect(user.reload.user_option.timezone).to eq("Australia/Melbourne")
        end
      end

      it "fails when user is suspended" do
        user.update!(suspended_till: 2.days.from_now, suspended_at: Time.zone.now)

        post "/session/email-login/#{email_token.token}.json"

        expect(response.status).to eq(200)

        expect(response.parsed_body["error"]).to eq(
          I18n.t("login.suspended", date: I18n.l(user.suspended_till, format: :date_only)),
        )
        expect(session[:current_user_id]).to eq(nil)
      end

      context "when user has 2-factor logins" do
        let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }
        let!(:user_second_factor_backup) { Fabricate(:user_second_factor_backup, user: user) }

        describe "errors on incorrect 2-factor" do
          context "when using totp method" do
            it "does not log in with incorrect two factor" do
              post "/session/email-login/#{email_token.token}.json",
                   params: {
                     second_factor_token: "0000",
                     second_factor_method: UserSecondFactor.methods[:totp],
                   }

              expect(response.status).to eq(200)

              expect(response.parsed_body["error"]).to eq(
                I18n.t("login.invalid_second_factor_code"),
              )
              expect(session[:current_user_id]).to eq(nil)
            end
          end

          context "when using backup code method" do
            it "does not log in with incorrect backup code" do
              post "/session/email-login/#{email_token.token}.json",
                   params: {
                     second_factor_token: "0000",
                     second_factor_method: UserSecondFactor.methods[:backup_codes],
                   }

              expect(response.status).to eq(200)
              expect(response.parsed_body["error"]).to eq(
                I18n.t("login.invalid_second_factor_code"),
              )
              expect(session[:current_user_id]).to eq(nil)
            end
          end
        end

        describe "allows successful 2-factor" do
          context "when using totp method" do
            it "logs in correctly" do
              post "/session/email-login/#{email_token.token}.json",
                   params: {
                     second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
                     second_factor_method: UserSecondFactor.methods[:totp],
                   }

              expect(response.parsed_body["success"]).to eq("OK")
              expect(session[:current_user_id]).to eq(user.id)
            end
          end

          context "when using backup code method" do
            it "logs in correctly" do
              post "/session/email-login/#{email_token.token}.json",
                   params: {
                     second_factor_token: "iAmValidBackupCode",
                     second_factor_method: UserSecondFactor.methods[:backup_codes],
                   }

              expect(response.parsed_body["success"]).to eq("OK")
              expect(session[:current_user_id]).to eq(user.id)
            end
          end
        end

        context "if the security_key_param is provided but only TOTP is enabled" do
          it "does not log in the user" do
            post "/session/email-login/#{email_token.token}.json",
                 params: {
                   second_factor_token: "foo",
                   second_factor_method: UserSecondFactor.methods[:totp],
                 }

            expect(response.status).to eq(200)

            expect(response.parsed_body["error"]).to eq(I18n.t("login.invalid_second_factor_code"))
            expect(session[:current_user_id]).to eq(nil)
          end
        end
      end

      context "when user has only security key enabled" do
        let!(:user_security_key) do
          Fabricate(
            :user_security_key,
            user: user,
            credential_id: valid_security_key_data[:credential_id],
            public_key: valid_security_key_data[:public_key],
          )
        end

        before do
          simulate_localhost_webauthn_challenge
          DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")

          # store challenge in server session by visiting the email login page
          get "/session/email-login/#{email_token.token}.json"
        end

        context "when the security key params are blank and a random second factor token is provided" do
          it "shows an error message and denies login" do
            post "/session/email-login/#{email_token.token}.json",
                 params: {
                   second_factor_token: "XXXXXXX",
                   second_factor_method: UserSecondFactor.methods[:totp],
                 }

            expect(response.status).to eq(200)
            expect(session[:current_user_id]).to eq(nil)
            response_body = response.parsed_body
            expect(response_body["error"]).to eq(I18n.t("login.not_enabled_second_factor_method"))
          end
        end

        context "when the security key params are invalid" do
          it "shows an error message and denies login" do
            post "/session/email-login/#{email_token.token}.json",
                 params: {
                   second_factor_token: {
                     signature: "bad_sig",
                     clientData: "bad_clientData",
                     credentialId: "bad_credential_id",
                     authenticatorData: "bad_authenticator_data",
                   },
                   second_factor_method: UserSecondFactor.methods[:security_key],
                 }

            expect(response.status).to eq(200)
            expect(session[:current_user_id]).to eq(nil)
            response_body = response.parsed_body
            expect(response_body["failed"]).to eq("FAILED")
            expect(response_body["error"]).to eq(I18n.t("webauthn.validation.not_found_error"))
          end
        end

        context "when the security key params are valid" do
          it "logs the user in" do
            post "/session/email-login/#{email_token.token}.json",
                 params: {
                   login: user.username,
                   password: "myawesomepassword",
                   second_factor_token: valid_security_key_auth_post_data,
                   second_factor_method: UserSecondFactor.methods[:security_key],
                 }

            expect(response.status).to eq(200)
            expect(response.parsed_body["error"]).not_to be_present
            user.reload

            expect(session[:current_user_id]).to eq(user.id)
            expect(user.user_auth_tokens.count).to eq(1)
          end
        end
      end

      context "when user has security key and totp enabled" do
        let!(:user_security_key) do
          Fabricate(
            :user_security_key,
            user: user,
            credential_id: valid_security_key_data[:credential_id],
            public_key: valid_security_key_data[:public_key],
          )
        end
        let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }

        it "doesn't allow logging in if the 2fa params are garbled" do
          post "/session/email-login/#{email_token.token}.json",
               params: {
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: "blah",
               }

          expect(response.status).to eq(200)
          expect(session[:current_user_id]).to eq(nil)
          response_body = response.parsed_body
          expect(response_body["error"]).to eq(I18n.t("login.invalid_second_factor_code"))
        end

        it "doesn't allow login if both of the 2fa params are blank" do
          post "/session/email-login/#{email_token.token}.json",
               params: {
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: "",
               }

          expect(response.status).to eq(200)
          expect(session[:current_user_id]).to eq(nil)
          response_body = response.parsed_body
          expect(response_body["error"]).to eq(I18n.t("login.invalid_second_factor_code"))
        end
      end
    end
  end

  describe "#create_login_code" do
    before { SiteSetting.enable_local_logins_via_code = true }

    def honeypot_magic(params)
      get "/session/hp.json"
      json = response.parsed_body
      params[:password_confirmation] = json["value"]
      params[:challenge] = json["challenge"].reverse
      params
    end

    it "returns a 404 when login via code is disabled" do
      SiteSetting.enable_local_logins_via_code = false

      post "/session/login-code.json", params: { email: user.email }

      expect(response.status).to eq(404)
    end

    it "allows requesting a code when the upcoming change is auto-promoted without the setting being toggled" do
      SiteSetting.remove_override!(:enable_local_logins_via_code)
      SiteSetting.promote_upcoming_changes_on_status = "alpha"

      post "/session/login-code.json", params: honeypot_magic(email: user.email)

      expect(response.status).to eq(200)
      expect(EmailLoginCode.for_email(user.email).count).to eq(1)
    end

    context "when local logins are disabled" do
      before { SiteSetting.enable_local_logins = false }

      it "returns a 404 because login via code is unavailable" do
        post "/session/login-code.json", params: { email: user.email }

        expect(response.status).to eq(404)
      end
    end

    context "when email login is disabled" do
      before { SiteSetting.enable_local_logins_via_email = false }

      it "returns a 404 because login via code is unavailable" do
        post "/session/login-code.json", params: { email: user.email }

        expect(response.status).to eq(404)
      end
    end

    context "when SSO is enabled" do
      before do
        SiteSetting.discourse_connect_url = "https://www.example.com/sso"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true
      end

      it "returns a 403" do
        post "/session/login-code.json", params: { email: user.email }

        expect(response.status).to eq(403)
      end
    end

    context "when the user is already logged in" do
      it "redirects home without generating a code" do
        sign_in(user)

        post "/session/login-code.json", params: { email: user.email }

        expect(response).to redirect_to("/")
        expect(EmailLoginCode.count).to eq(0)
      end
    end

    it "returns a 400 for an invalid email" do
      post "/session/login-code.json", params: honeypot_magic(email: "not-an-email")

      expect(response.status).to eq(400)
    end

    it "responds with success but no code when the honeypot fails" do
      post "/session/login-code.json", params: { email: user.email }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq("OK")
      expect(EmailLoginCode.count).to eq(0)
    end

    it "generates a code and enqueues the email for an existing user" do
      expect_enqueued_with(job: :send_email_login_code, args: { to_address: user.email }) do
        post "/session/login-code.json", params: honeypot_magic(email: user.email)
      end

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq("OK")
      expect(EmailLoginCode.for_email(user.email).count).to eq(1)
    end

    context "when requesting a code for an email invite" do
      let(:invite) { Fabricate(:invite, email: "invited@example.com") }

      it "uses the invite's email instead of a supplied email" do
        expect_enqueued_with(job: :send_email_login_code, args: { to_address: invite.email }) do
          post "/session/login-code.json",
               params: honeypot_magic(email: "attacker@example.com", invite_key: invite.invite_key)
        end

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(EmailLoginCode.for_email(invite.email).count).to eq(1)
        expect(EmailLoginCode.for_email("attacker@example.com")).to be_empty
      end

      it "returns the generic success response when the invite is not redeemable" do
        invite.update!(expires_at: 1.day.ago)

        post "/session/login-code.json", params: honeypot_magic(invite_key: invite.invite_key)

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(EmailLoginCode.for_email(invite.email)).to be_empty
      end

      it "returns generic success without emailing a code for a normalized-only match" do
        SiteSetting.normalize_emails = true
        user.update!(email: "foobar@example.com")
        invite.update!(email: "foo.bar@example.com")

        expect_not_enqueued_with(job: :send_email_login_code) do
          post "/session/login-code.json", params: honeypot_magic(invite_key: invite.invite_key)
        end

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(EmailLoginCode.for_email(invite.email)).to be_empty
      end

      it "sends a code when the invite belongs to an existing user whose domain is blocked" do
        Fabricate(:user, email: invite.email)
        SiteSetting.blocked_email_domains = "example.com"

        expect_enqueued_with(job: :send_email_login_code, args: { to_address: invite.email }) do
          post "/session/login-code.json", params: honeypot_magic(invite_key: invite.invite_key)
        end

        expect(response.status).to eq(200)
        expect(EmailLoginCode.for_email(invite.email).count).to eq(1)
      end
    end

    it "does not generate a code for an address that only matches after normalization" do
      SiteSetting.normalize_emails = true
      user.update!(email: "foobar@example.com")
      alias_email = "foo.bar@example.com"

      expect_not_enqueued_with(job: :send_email_login_code, args: { to_address: alias_email }) do
        post "/session/login-code.json", params: honeypot_magic(email: alias_email)
      end

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq("OK")
      expect(EmailLoginCode.for_email(alias_email)).to be_empty
    end

    it "renders the same response for existing and unknown emails" do
      post "/session/login-code.json", params: honeypot_magic(email: user.email)
      expect(response.status).to eq(200)
      existing_email_body = response.body

      post "/session/login-code.json", params: honeypot_magic(email: "unknown@example.com")

      expect(response.status).to eq(200)
      expect(response.body).to eq(existing_email_body)
    end

    context "when signing up with an email from a disallowed domain" do
      before do
        user
        SiteSetting.allowed_email_domains = "allowed.com"
      end

      it "returns the not allowed error without sending a code for any email" do
        expect_not_enqueued_with(job: :send_email_login_code) do
          post "/session/login-code.json", params: honeypot_magic(email: user.email, signup: true)
          existing_email_response = response.parsed_body

          post "/session/login-code.json",
               params: honeypot_magic(email: "unknown@example.com", signup: true)

          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq(existing_email_response)
          expect(response.parsed_body["error"]).to eq(
            User.new.errors.full_message(:email, I18n.t("user.email.not_allowed")),
          )
        end
      end
    end

    context "when the signup IP has reached the account limit" do
      let(:ip_address) { "192.0.2.1" }

      before do
        Fabricate(:user, ip_address:, trust_level: TrustLevel[0])
        SiteSetting.max_new_accounts_per_registration_ip = 1
      end

      it "returns the account limit error without sending a code for any email" do
        expect_not_enqueued_with(job: :send_email_login_code) do
          post "/session/login-code.json",
               params: honeypot_magic(email: user.email, signup: true),
               env: {
                 REMOTE_ADDR: ip_address,
               }
          existing_email_response = response.parsed_body

          post "/session/login-code.json",
               params: honeypot_magic(email: "unknown@example.com", signup: true),
               env: {
                 REMOTE_ADDR: ip_address,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq(existing_email_response)
          expect(response.parsed_body["error"]).to eq(
            I18n.t(
              "activerecord.errors.models.user.attributes.ip_address.max_new_accounts_per_registration_ip",
            ),
          )
        end

        expect(EmailLoginCode.count).to eq(0)
      end

      it "continues to send login codes for existing accounts" do
        expect_enqueued_with(job: :send_email_login_code, args: { to_address: user.email }) do
          post "/session/login-code.json",
               params: honeypot_magic(email: user.email, signup: false),
               env: {
                 REMOTE_ADDR: ip_address,
               }
        end

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(EmailLoginCode.for_email(user.email).count).to eq(1)
      end
    end

    context "when rate limited" do
      before { RateLimiter.enable }

      it "rate limits requests per IP per minute" do
        6.times do |index|
          post "/session/login-code.json", params: { email: "user#{index}@example.com" }
          expect(response.status).to eq(200)
        end

        post "/session/login-code.json", params: { email: "another@example.com" }

        expect(response.status).to eq(429)
      end

      it "rate limits requests per IP per hour" do
        freeze_time

        30.times do |index|
          post "/session/login-code.json", params: { email: "user#{index}@example.com" }
          expect(response.status).to eq(200)
          freeze_time 1.minute.from_now
        end

        post "/session/login-code.json", params: { email: "another@example.com" }

        expect(response.status).to eq(429)
      end

      it "rate limits requests per email" do
        freeze_time

        3.times do
          post "/session/login-code.json", params: { email: user.email }
          expect(response.status).to eq(200)
          freeze_time 2.minutes.from_now
        end

        post "/session/login-code.json", params: { email: user.email }

        expect(response.status).to eq(429)
      end

      it "counts codes against the invite's address when the invite key is padded" do
        freeze_time
        invite = Fabricate(:invite, email: "invited@example.com")

        3.times do
          post "/session/login-code.json", params: honeypot_magic(invite_key: invite.invite_key)
          expect(response.status).to eq(200)
          freeze_time 2.minutes.from_now
        end

        post "/session/login-code.json", params: honeypot_magic(invite_key: invite.invite_key)

        expect(response.status).to eq(429)

        [
          { invite_key: "#{invite.invite_key} " },
          { invite_key: " #{invite.invite_key}\n" },
          { invite_key: " #{invite.invite_key}", email: "attacker@example.com" },
        ].each do |padded_params|
          expect_not_enqueued_with(
            job: :send_email_login_code,
            args: {
              to_address: invite.email,
            },
          ) { post "/session/login-code.json", params: honeypot_magic(padded_params) }

          expect(response.status).to eq(429)
        end
      end
    end
  end

  describe "#verify_login_code" do
    let(:login_code) { EmailLoginCode.generate!(email: user.email) }
    let(:code) { login_code.code }

    before { SiteSetting.enable_local_logins_via_code = true }

    def begin_discourse_connect_provider_handoff
      sso = DiscourseConnectBase.new
      sso.nonce = "handoffnonce"
      sso.sso_secret = "topsecret"
      sso.return_sso_url = "http://ask.example.com/sso"

      SiteSetting.enable_discourse_connect_provider = true
      SiteSetting.discourse_connect_provider_secrets = "ask.example.com|#{sso.sso_secret}"
      cookies[:sso_payload] = sso.payload

      sso.payload
    end

    it "filters the code from the logged parameters" do
      logged_params = nil
      callback = ->(*args) { logged_params = args.last[:params] }

      ActiveSupport::Notifications.subscribed(callback, "start_processing.action_controller") do
        post "/session/login-code/verify.json", params: { email: user.email, login_code: code }
      end

      expect(response.parsed_body.dig("user", "username")).to eq(user.username)
      expect(logged_params["login_code"]).to eq("[FILTERED]")
    end

    it "returns a 404 when login via code is disabled" do
      SiteSetting.enable_local_logins_via_code = false

      post "/session/login-code/verify.json", params: { email: user.email, login_code: "123456" }

      expect(response.status).to eq(404)
    end

    context "when local logins are disabled" do
      before { SiteSetting.enable_local_logins = false }

      it "returns a 404 because login via code is unavailable" do
        post "/session/login-code/verify.json", params: { email: user.email, login_code: "123456" }

        expect(response.status).to eq(404)
      end
    end

    context "when email login is disabled" do
      before { SiteSetting.enable_local_logins_via_email = false }

      it "returns a 404 because login via code is unavailable" do
        post "/session/login-code/verify.json", params: { email: user.email, login_code: "123456" }

        expect(response.status).to eq(404)
      end
    end

    context "when SSO is enabled" do
      before do
        SiteSetting.discourse_connect_url = "https://www.example.com/sso"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true
      end

      it "returns a 403" do
        post "/session/login-code/verify.json", params: { email: user.email, login_code: "123456" }

        expect(response.status).to eq(403)
      end
    end

    it "redirects home when the user is already logged in" do
      sign_in(user)

      post "/session/login-code/verify.json", params: { email: user.email, login_code: "123456" }

      expect(response).to redirect_to("/")
    end

    it "returns a 400 for a malformed code" do
      post "/session/login-code/verify.json", params: { email: user.email, login_code: "abc" }

      expect(response.status).to eq(400)
    end

    it "renders an error when no code was requested" do
      post "/session/login-code/verify.json", params: { email: user.email, login_code: "123456" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
      expect(session[:current_user_id]).to be_nil
    end

    it "renders an error for a wrong code" do
      user.update!(active: false)
      wrong_code = code == "000000" ? "000001" : "000000"

      post "/session/login-code/verify.json",
           params: {
             email: user.email,
             login_code: wrong_code,
             confirm_password_removal: true,
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq("error" => I18n.t("email_login_code.invalid_code"))
      expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
      expect(session[:current_user_id]).to be_nil
    end

    context "when the site is archived" do
      before { SiteSetting.site_archived = true }

      it "still logs in an existing user with a correct code" do
        post "/session/login-code/verify.json", params: { email: user.email, login_code: code }

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("user", "username")).to eq(user.username)
        expect(session[:current_user_id]).to eq(user.id)
        expect(EmailLoginCode.active.for_email(user.email)).to be_empty
      end

      it "does not create an account for an unknown email" do
        new_email = "archived-new-user@example.com"
        new_code = EmailLoginCode.generate!(email: new_email)

        expect do
          post "/session/login-code/verify.json",
               params: {
                 email: new_email,
                 login_code: new_code.code,
                 username: "archived-new-user",
               }
        end.not_to change { User.count }

        expect(response.status).to eq(503)
        expect(response.parsed_body["errors"]).to include(I18n.t("site_archived_error"))
        expect(session[:current_user_id]).to be_nil
        expect(EmailLoginCode.active.for_email(new_email)).not_to be_empty
      end
    end

    it "logs in an existing user with a correct code and grants fresh login trust" do
      freeze_time
      post "/session/login-code/verify.json", params: { email: user.email, login_code: code }

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("user", "username")).to eq(user.username)
      expect(session[:current_user_id]).to eq(user.id)
      expect(EmailLoginCode.active.for_email(user.email)).to be_empty

      get "/u/trusted-session.json"
      expect(response.parsed_body["success"]).to eq("OK")

      freeze_time 6.minutes.from_now
      get "/u/trusted-session.json"
      expect(response.parsed_body["failed"]).to eq("FAILED")
    end

    it "removes an unverified registration password before logging in with a code" do
      user.update!(active: false)
      post "/session/login-code/verify.json", params: { email: user.email, login_code: code }

      expect(response.parsed_body).to eq("password_removal_required" => true)
      expect(session[:current_user_id]).to be_nil
      expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
      expect(user).not_to be_active
      expect(login_code.reload.consumed_at).to be_nil

      post "/session/login-code/verify.json",
           params: {
             email: user.email,
             login_code: code,
             confirm_password_removal: true,
           }

      expect(session[:current_user_id]).to eq(user.id)
      expect(response.parsed_body["redirect_url"]).to be_nil
      expect(user.reload.confirm_password?("myawesomepassword")).to eq(false)
    end

    context "when activation fails validation" do
      before do
        user.update!(active: false)
        field = Fabricate(:user_field, show_on_profile: true)
        user.set_user_field(field.id, "newlyblocked")
        user.custom_fields["activation_reminder"] = true
        user.save!
        Fabricate(:watched_word, word: "newlyblocked", action: WatchedWord.actions[:block])
      end

      it "returns an error without signing in or consuming the login code" do
        post "/session/login-code/verify.json",
             params: {
               email: user.email,
               login_code: code,
               confirm_password_removal: true,
             }

        expect(response.parsed_body).to eq("error" => I18n.t("email_login_code.invalid_code"))
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "returns an error without signing in or redeeming the invite" do
        invite = Fabricate(:invite, email: nil)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               email: user.email,
               login_code: code,
               confirm_password_removal: true,
             }

        expect(response.parsed_body).to eq("error" => I18n.t("email_login_code.invalid_code"))
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
        expect(invite.reload).not_to be_redeemed
      end
    end

    it "preserves a provider handoff after removing an unverified password" do
      host! Discourse.current_hostname
      user.update!(active: false)
      begin_discourse_connect_provider_handoff

      post "/session/login-code/verify.json",
           params: {
             email: user.email,
             login_code: code,
             confirm_password_removal: true,
           }
      expect(cookies[:sso_payload]).to be_blank
      expect(response.status).to eq(302)
      expect(response.location).to start_with("http://ask.example.com/sso")
    end

    it "activates the address the code was sent to when the primary email was changed before verification" do
      deactivated_user =
        Fabricate(:user, email: "person@example.com", password: "supersecurepassword")
      Fabricate(:secondary_email, user: deactivated_user, email: "person.alt@example.com")
      domain_group = Fabricate(:group, automatic_membership_email_domains: "other.example.org")
      deactivated_user.deactivate(Discourse.system_user)

      put "/u/update-activation-email.json",
          params: {
            username: deactivated_user.username,
            password: "supersecurepassword",
            email: "person@other.example.org",
          }
      expect(response.status).to eq(200)

      secondary_code = EmailLoginCode.generate!(email: "person.alt@example.com")
      post "/session/login-code/verify.json",
           params: {
             email: secondary_code.email,
             login_code: secondary_code.code,
             confirm_password_removal: true,
           }
      expect(response.status).to eq(200)

      deactivated_user.reload
      expect(deactivated_user).to be_active
      expect(deactivated_user.email).to eq("person.alt@example.com")
      expect(UserEmail.exists?(email: "person@other.example.org")).to eq(false)
      expect(domain_group.reload.users).not_to include(deactivated_user)
    end

    context "when verifying a code for an email invite" do
      let(:invite) { Fabricate(:invite, email: "invited@example.com") }
      let(:topic) { Fabricate(:topic) }
      let(:login_code) { EmailLoginCode.generate!(email: invite.email) }

      before { invite.update!(topics: [topic]) }

      it "creates a passwordless account, redeems the invite, and returns its destination" do
        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               email: "attacker@example.com",
               login_code: code,
               username: "invited-person",
             }

        invited_user = User.find_by_email(invite.email)

        expect(response.status).to eq(200)
        expect(response.parsed_body["account_created"]).to eq(true)
        expect(response.parsed_body["redirect_url"]).to eq(topic.relative_url)
        expect(session[:current_user_id]).to eq(invited_user.id)
        expect(invited_user).to be_active
        expect(invited_user).to be_email_confirmed
        expect(invited_user.user_password).to be_nil
        expect(invite.reload).to be_redeemed
        expect(login_code.reload.consumed_at).to be_present
      end

      it "keeps the invite and code available until a username is chosen" do
        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["username_required"]).to eq(true)
        expect(User.find_by_email(invite.email)).to be_nil
        expect(session[:current_user_id]).to be_nil
        expect(invite.reload).not_to be_redeemed
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "returns the invitee trust level for the deferred avatar selector" do
        SiteSetting.default_trust_level = 0
        SiteSetting.default_invitee_trust_level = 2

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["username_required"]).to eq(true)
        expect(response.parsed_body["trust_level"]).to eq(2)
      end

      it "activates an existing inactive invitee and keeps them signed in" do
        user.update!(email: invite.email, active: false)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.parsed_body).to eq("password_removal_required" => true)
        expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
        expect(invite.reload).not_to be_redeemed
        expect(login_code.reload.consumed_at).to be_nil
        expect(session[:current_user_id]).to be_nil

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
               confirm_password_removal: true,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to be_nil
        expect(invite.reload).to be_redeemed
        expect(login_code.reload.consumed_at).to be_present
        expect(response.parsed_body["redirect_url"]).to eq(topic.relative_url)
        expect(user.reload.confirm_password?("myawesomepassword")).to eq(false)

        get "/session/current.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("current_user", "id")).to eq(user.id)
      end

      it "redeems an invite addressed to an existing user's secondary email" do
        Fabricate(:secondary_email, user:, email: invite.email)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to be_nil
        expect(invite.reload).to be_redeemed
        expect(login_code.reload.consumed_at).to be_present

        get "/session/current.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("current_user", "id")).to eq(user.id)
      end

      it "rejects a suspended invitee without consuming the invite or code" do
        user.update!(
          email: invite.email,
          suspended_till: 2.days.from_now,
          suspended_at: Time.zone.now,
        )

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(
          "error" => user.suspended_message,
          "reason" => "suspended",
        )
        expect(session[:current_user_id]).to be_nil
        expect(invite.reload).not_to be_redeemed
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "rejects an invitee from a blocked IP without consuming the invite or code" do
        user.update!(email: invite.email)
        Fabricate(:screened_ip_address, ip_address: "192.0.2.1")

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             },
             headers: {
               "REMOTE_ADDR" => "192.0.2.1",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("login.not_allowed_from_ip_address", username: user.username),
        )
        expect(session[:current_user_id]).to be_nil
        expect(invite.reload).not_to be_redeemed
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "rejects an invited admin from an IP outside the admin allowlist" do
        SiteSetting.use_admin_ip_allowlist = true
        user.update!(email: invite.email, admin: true)
        Fabricate(
          :screened_ip_address,
          ip_address: "192.0.2.2",
          action_type: ScreenedIpAddress.actions[:allow_admin],
        )

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             },
             headers: {
               "REMOTE_ADDR" => "192.0.2.1",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("login.admin_not_allowed_from_ip_address", username: user.username),
        )
        expect(session[:current_user_id]).to be_nil
        expect(invite.reload).not_to be_redeemed
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "rejects an unapproved invitee without consuming the invite or code" do
        SiteSetting.must_approve_users = true
        user.update!(email: invite.email, approved: false)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(I18n.t("login.not_approved"))
        expect(session[:current_user_id]).to be_nil
        expect(invite.reload).not_to be_redeemed
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "does not consume the code when the invite expires before verification" do
        invite.update!(expires_at: 1.day.ago)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      end
    end

    it "explains when the user has already redeemed a reusable invite without consuming the code" do
      invite = Fabricate(:invite, email: nil, max_redemptions_allowed: 5)
      Fabricate(:invited_user, invite:, user:)

      post "/session/login-code/verify.json",
           params: {
             invite_key: invite.invite_key,
             email: user.email,
             login_code: code,
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).to eq(I18n.t("invite.existing_user_already_redemeed"))
      expect(session[:current_user_id]).to be_nil
      expect(login_code.reload.consumed_at).to be_nil
    end

    context "when verifying a code for a domain-scoped invite" do
      let(:invite) { Fabricate(:invite, email: nil, domain: "allowed.example") }
      let(:login_code) { EmailLoginCode.generate!(email: "person@blocked.example") }

      it "activates the address the code was sent to when the primary email was changed before verification" do
        deactivated_user =
          Fabricate(:user, email: "person@example.com", password: "supersecurepassword")
        Fabricate(:secondary_email, user: deactivated_user, email: "person@allowed.example")
        domain_group = Fabricate(:group, automatic_membership_email_domains: "other.example.org")
        deactivated_user.deactivate(Discourse.system_user)

        put "/u/update-activation-email.json",
            params: {
              username: deactivated_user.username,
              password: "supersecurepassword",
              email: "person@other.example.org",
            }
        expect(response.status).to eq(200)

        secondary_code = EmailLoginCode.generate!(email: "person@allowed.example")
        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               email: secondary_code.email,
               login_code: secondary_code.code,
               confirm_password_removal: true,
             }
        expect(response.status).to eq(200)

        deactivated_user.reload
        expect(deactivated_user).to be_active
        expect(deactivated_user.email).to eq("person@allowed.example")
        expect(UserEmail.exists?(email: "person@other.example.org")).to eq(false)
        expect(domain_group.reload.users).not_to include(deactivated_user)
        expect(invite.reload).to be_redeemed
      end

      it "accepts a verified secondary email when the primary email is outside the allowed domain" do
        user.update!(email: "person@blocked.example")
        secondary_email = Fabricate(:secondary_email, user:, email: "person@allowed.example")
        secondary_code = EmailLoginCode.generate!(email: secondary_email.email)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               email: secondary_email.email,
               login_code: secondary_code.code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to be_nil
        expect(invite.reload).to be_redeemed
        expect(secondary_code.reload.consumed_at).to be_present

        get "/session/current.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("current_user", "id")).to eq(user.id)
      end

      it "rejects an email outside the allowed domain without consuming its code" do
        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               email: login_code.email,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      end
    end

    context "when an existing invited user has TOTP enabled" do
      let(:invite) { Fabricate(:invite, email: "existing-invitee@example.com") }
      let(:login_code) { EmailLoginCode.generate!(email: invite.email) }
      let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user:) }

      before { user.update!(email: invite.email) }

      it "requires the second factor before redeeming the invite" do
        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["second_factor_required"]).to eq(true)
        expect(session[:current_user_id]).to be_nil
        expect(invite.reload).not_to be_redeemed
        expect(EmailLoginCode.active.for_email(invite.email)).to contain_exactly(login_code)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
               second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
               second_factor_method: UserSecondFactor.methods[:totp],
             }

        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to eq(user.id)
        expect(invite.reload).to be_redeemed
        expect(login_code.reload.consumed_at).to be_present
      end
    end

    it "follows a pending DiscourseConnect provider handoff for an existing user" do
      begin_discourse_connect_provider_handoff

      post "/session/login-code/verify.json", params: { email: user.email, login_code: code }

      expect(response.status).to eq(302)
      expect(response.location).to start_with("http://ask.example.com/sso")
    end

    context "when a pending DiscourseConnect provider handoff meets an invite" do
      let(:invite) { Fabricate(:invite, email: "invited@example.com") }
      let(:login_code) { EmailLoginCode.generate!(email: invite.email) }

      it "hands the provider URL to a newly created account instead of the invite topic" do
        invite.update!(topics: [Fabricate(:topic)])
        begin_discourse_connect_provider_handoff

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
               username: "invited-person",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["account_created"]).to eq(true)
        expect(response.parsed_body["redirect_url"]).to include("/session/sso_provider?sso=")
        expect(cookies[:sso_payload]).to be_blank
      end

      it "follows the handoff for an existing user rather than dropping it" do
        user.update!(email: invite.email)
        begin_discourse_connect_provider_handoff

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: code,
             }

        expect(response.status).to eq(302)
        expect(response.location).to start_with("http://ask.example.com/sso")
        expect(session[:current_user_id]).to eq(user.id)
        expect(invite.reload).to be_redeemed
        expect(cookies[:sso_payload]).to be_blank
      end
    end

    it "does not log in with a code issued for a normalized email alias" do
      SiteSetting.normalize_emails = true
      user.update!(email: "foobar@example.com")
      alias_email = "foo.bar@example.com"
      alias_login_code = EmailLoginCode.generate!(email: alias_email)

      post "/session/login-code/verify.json",
           params: {
             email: alias_email,
             login_code: alias_login_code.code,
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
      expect(session[:current_user_id]).to be_nil
      expect(alias_login_code.reload.consumed_at).to be_nil
    end

    it "does not log in a suspended user" do
      user.update!(suspended_till: 2.days.from_now, suspended_at: Time.zone.now)

      post "/session/login-code/verify.json", params: { email: user.email, login_code: code }

      expect(response.status).to eq(200)
      expect(response.parsed_body["reason"]).to eq("suspended")
      expect(session[:current_user_id]).to be_nil
    end

    it "shows the pending approval result for an existing unapproved user" do
      SiteSetting.must_approve_users = true

      post "/session/login-code/verify.json", params: { email: user.email, login_code: code }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq("pending_approval" => true)
      expect(session[:current_user_id]).to be_nil
      expect(login_code.reload.consumed_at).to be_present
    end

    context "when the email does not belong to a user" do
      let(:login_code) { EmailLoginCode.generate!(email: "newuser@example.com") }

      it "rejects caller-supplied reserved and route-conflicting usernames without consuming the code" do
        %w[MoDeRaToR ACCOUNT-CREATED].each do |username|
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username:,
               }

          expect(response.parsed_body["username_errors"]).to include(
            I18n.t("login.reserved_username"),
          ),
          username
          expect(User.find_by_email("newuser@example.com")).to be_nil
          expect(ReviewableUser.count).to eq(0)
          expect(session[:current_user_id]).to be_nil
          expect(login_code.reload.consumed_at).to be_nil
        end

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "valid-chosen-name",
             }

        expect(response.parsed_body["account_created"]).to eq(true)
        expect(User.find_by_email("newuser@example.com").username).to eq("valid-chosen-name")
      end

      it "rejects reserved and route-conflicting usernames on an approval continuation" do
        Jobs.run_immediately!
        SiteSetting.must_approve_users = true

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }
        signup_token = response.parsed_body["signup_token"]

        %w[MoDeRaToR ACCOUNT-CREATED].each do |username|
          post "/session/login-code/verify.json", params: { signup_token:, username: }

          expect(response.parsed_body["error"]).to include(I18n.t("login.reserved_username"))
          expect(User.find_by_email("newuser@example.com")).to be_nil
          expect(ReviewableUser.count).to eq(0)
          expect(session[:current_user_id]).to be_nil
          expect(login_code.reload.consumed_at).to be_nil
        end

        post "/session/login-code/verify.json",
             params: {
               signup_token:,
               username: "valid-chosen-name",
             }

        expect(response.parsed_body).to eq("pending_approval" => true)
        expect(User.find_by_email("newuser@example.com").username).to eq("valid-chosen-name")
        expect(ReviewableUser.count).to eq(1)
      end

      it "collects identity before creating a passwordless account awaiting approval" do
        Jobs.run_immediately!
        SiteSetting.must_approve_users = true
        SiteSetting.full_name_requirement = "required_at_signup"
        user_field = Fabricate(:user_field, name: "Occupation")

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        signup_token = response.parsed_body["signup_token"]
        expect(response.status).to eq(200)
        expect(response.parsed_body["signup_details_required"]).to eq(true)
        expect(response.parsed_body["username"]).to be_nil
        expect(signup_token).to be_present
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil

        post "/session/login-code/verify.json",
             params: {
               signup_token:,
               username: "chosen-name",
               name: "Chosen Name",
               user_fields: {
                 user_field.id => "Engineer",
               },
             }

        new_user = User.find_by_email("newuser@example.com")
        reviewable = ReviewableUser.find_by(target: new_user)
        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq("pending_approval" => true)
        expect(new_user).to be_active
        expect(new_user).not_to be_approved
        expect(new_user.username).to eq("chosen-name")
        expect(new_user.name).to eq("Chosen Name")
        expect(new_user.custom_fields["user_field_#{user_field.id}"]).to eq("Engineer")
        expect(new_user.user_password).to be_nil
        expect(reviewable.payload.slice("username", "name")).to eq(
          "username" => "chosen-name",
          "name" => "Chosen Name",
        )
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_present
      end

      it "allows correcting an invalid password without consuming the verified proof" do
        SiteSetting.must_approve_users = true

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }
        signup_token = response.parsed_body["signup_token"]

        post "/session/login-code/verify.json",
             params: {
               signup_token:,
               username: "valid-name",
               password: "x" * (User.max_password_length + 1),
             }

        expect(response.parsed_body["error"]).to be_present
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(login_code.reload.consumed_at).to be_nil

        post "/session/login-code/verify.json",
             params: {
               signup_token:,
               username: "valid-name",
               password: "short",
             }

        expect(response.parsed_body["password_error"]).to be_present
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(login_code.reload.consumed_at).to be_nil

        password = "a-secure-password-42!"
        post "/session/login-code/verify.json",
             params: {
               signup_token:,
               username: "valid-name",
               password:,
             }

        expect(response.parsed_body).to eq("pending_approval" => true)
        new_user = User.find_by_email("newuser@example.com")
        expect(new_user.username).to eq("valid-name")
        expect(new_user.confirm_password?(password)).to eq(true)
        expect(session[:current_user_id]).to be_nil
      end

      it "rejects an expired or reused signup proof" do
        SiteSetting.must_approve_users = true

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }
        signup_token = response.parsed_body["signup_token"]

        freeze_time 11.minutes.from_now do
          post "/session/login-code/verify.json", params: { signup_token:, username: "too-late" }
        end

        expect(response.parsed_body).to eq("error" => I18n.t("email_login_code.invalid_code"))
        expect(User.find_by_email("newuser@example.com")).to be_nil

        fresh_code = EmailLoginCode.generate!(email: "newuser@example.com")
        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: fresh_code.code,
             }
        fresh_token = response.parsed_body["signup_token"]
        post "/session/login-code/verify.json",
             params: {
               signup_token: fresh_token,
               username: "created-once",
             }
        expect(response.parsed_body).to eq("pending_approval" => true)

        post "/session/login-code/verify.json",
             params: {
               signup_token: fresh_token,
               username: "created-twice",
             }

        expect(response.parsed_body).to eq("error" => I18n.t("email_login_code.invalid_code"))
        expect(UserEmail.where(email: "newuser@example.com").count).to eq(1)
        expect(session[:current_user_id]).to be_nil
      end

      it "does not turn a signup continuation into an existing-account login" do
        SiteSetting.must_approve_users = true

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }
        signup_token = response.parsed_body["signup_token"]
        existing_user = Fabricate(:user, email: "newuser@example.com")
        Fabricate(:user_second_factor_totp, user: existing_user)

        post "/session/login-code/verify.json",
             params: {
               signup_token:,
               username: "should-not-login",
             }

        expect(response.parsed_body).to eq("error" => I18n.t("email_login_code.invalid_code"))
        expect(response.body).not_to include(existing_user.username)
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "keeps auto-approved domains on the immediate account creation path" do
        SiteSetting.must_approve_users = true
        SiteSetting.auto_approve_email_domains = "example.com"

        post "/session/login-code/verify.json",
             params: {
               email: " NEWUSER@example.com ",
               login_code: code,
               username: "newuser",
             }

        new_user = User.find_by_email("newuser@example.com")
        expect(response.parsed_body["account_created"]).to eq(true)
        expect(new_user).to be_approved
        expect(session[:current_user_id]).to eq(new_user.id)
      end

      it "does not allow the client to enable generated username completion" do
        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               generated_username: true,
             }

        expect(response.parsed_body["username_required"]).to eq(true)
        expect(response.parsed_body["generated_username"]).to eq(false)
        expect(
          request.server_session[SessionController::GENERATED_USERNAME_SIGNUP_INDEX_KEY],
        ).to be_nil
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "rejects invalid generated candidates and falls back to manual selection after bounded retries" do
        plugin_instance = Plugin::Instance.new
        modifier = proc { |_, _, _, _, _| :generated }
        plugin_instance.register_modifier(:email_login_code_username_mode, &modifier)
        UserNameSuggester.stubs(:suggest).returns("account-created")
        RandomUsernameGenerator
          .expects(:generate)
          .times(4)
          .returns("moderator", "account-created", "admin", "account-created")

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(
          response.parsed_body.slice("username_required", "generated_username", "username"),
        ).to eq("username_required" => true, "generated_username" => false, "username" => nil)
        expect(login_code.reload.consumed_at).to be_nil
      ensure
        if plugin_instance && modifier
          DiscoursePluginRegistry.unregister_modifier(
            plugin_instance,
            :email_login_code_username_mode,
            &modifier
          )
        end
      end

      it "returns a fresh valid candidate when a generated username becomes route-conflicting" do
        plugin_instance = Plugin::Instance.new
        modifier = proc { |_, _, _, _, _| :generated }
        plugin_instance.register_modifier(:email_login_code_username_mode, &modifier)
        UserNameSuggester.stubs(:suggest).returns("first-candidate", "second-candidate")
        UsernameValidator
          .stubs(:clashing_with_existing_route?)
          .with("first-candidate")
          .returns(false, true)
        UsernameValidator
          .stubs(:clashing_with_existing_route?)
          .with("second-candidate")
          .returns(false)

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }
        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "first-candidate",
             }

        expect(
          response.parsed_body.slice("username_required", "generated_username", "username"),
        ).to eq(
          "username_required" => true,
          "generated_username" => true,
          "username" => "second-candidate",
        )
        expect(login_code.reload.consumed_at).to be_nil
      ensure
        if plugin_instance && modifier
          DiscoursePluginRegistry.unregister_modifier(
            plugin_instance,
            :email_login_code_username_mode,
            &modifier
          )
        end
      end

      it "returns a fresh generated candidate after a collision without consuming the code" do
        plugin_instance = Plugin::Instance.new
        modifier = proc { |_, _, _| :generated }
        plugin_instance.register_modifier(:email_login_code_username_mode, &modifier)
        UserNameSuggester.stubs(:suggest).returns("first-candidate", "second-candidate")

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }
        Fabricate(:user, username: response.parsed_body["username"])

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "first-candidate",
             }

        expect(
          response.parsed_body.slice("username_required", "generated_username", "username"),
        ).to eq(
          "username_required" => true,
          "generated_username" => true,
          "username" => "second-candidate",
        )
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(login_code.reload.consumed_at).to be_nil

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "second-candidate",
               generated_username: false,
             }

        expect(response.parsed_body["account_created"]).to eq(true)
        expect(User.find_by_email("newuser@example.com").username).to eq("second-candidate")
        expect(
          request.server_session[SessionController::GENERATED_USERNAME_SIGNUP_INDEX_KEY],
        ).to be_nil
        expect(
          request.server_session[
            "#{SessionController::GENERATED_USERNAME_SIGNUP_KEY_PREFIX}#{login_code.id}"
          ],
        ).to be_nil
      ensure
        if plugin_instance && modifier
          DiscoursePluginRegistry.unregister_modifier(
            plugin_instance,
            :email_login_code_username_mode,
            &modifier
          )
        end
      end

      it "clears generated proofs when a different existing account authenticates" do
        plugin_instance = Plugin::Instance.new
        modifier = proc { |_, _, _, _, _| :generated }
        plugin_instance.register_modifier(:email_login_code_username_mode, &modifier)

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }
        proof_key = "#{SessionController::GENERATED_USERNAME_SIGNUP_KEY_PREFIX}#{login_code.id}"
        expect(request.server_session[proof_key]).to be_present

        existing_user = Fabricate(:user, email: "existing@example.com")
        existing_code = EmailLoginCode.generate!(email: existing_user.email)
        post "/session/login-code/verify.json",
             params: {
               email: existing_user.email,
               login_code: existing_code.code,
             }

        expect(session[:current_user_id]).to eq(existing_user.id)
        expect(request.server_session[proof_key]).to be_nil
        expect(
          request.server_session[SessionController::GENERATED_USERNAME_SIGNUP_INDEX_KEY],
        ).to be_nil
      ensure
        if plugin_instance && modifier
          DiscoursePluginRegistry.unregister_modifier(
            plugin_instance,
            :email_login_code_username_mode,
            &modifier
          )
        end
      end

      it "returns the default trust level for the deferred avatar selector" do
        SiteSetting.default_trust_level = 1
        SiteSetting.default_invitee_trust_level = 2

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["username_required"]).to eq(true)
        expect(response.parsed_body["trust_level"]).to eq(1)
      end

      it "tells the deferred avatar selector whether the avatar can be edited" do
        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.parsed_body["can_edit_avatar"]).to eq(true)

        SiteSetting.auth_overrides_avatar = true
        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.parsed_body["can_edit_avatar"]).to eq(false)
      end

      it "waits for username selection before creating or authenticating an account" do
        User.set_callback(:create, :after, :ensure_in_trust_level_group)

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["username_required"]).to eq(true)
        expect(response.parsed_body["username"]).to be_nil
        expect(response.parsed_body["avatar_template"]).to be_nil
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "chosen-name",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["account_created"]).to eq(true)
        expect(response.parsed_body["can_upload_avatar"]).to eq(true)
        new_user = User.find_by_email("newuser@example.com")
        expect(new_user).to be_active
        expect(new_user.username).to eq("chosen-name")
        expect(session[:current_user_id]).to eq(new_user.id)
      ensure
        User.skip_callback(:create, :after, :ensure_in_trust_level_group)
      end

      it "rejects a taken username without creating an account or consuming the code" do
        Fabricate(:user, username: "chosen-name")

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "chosen-name",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["username_errors"]).to be_present
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "defers a pending DiscourseConnect provider handoff until signup is complete" do
        payload = begin_discourse_connect_provider_handoff

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.parsed_body["username_required"]).to eq(true)
        expect(cookies[:sso_payload]).to be_present
        expect(session[:current_user_id]).to be_nil

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "chosen-name",
             }

        body = response.parsed_body
        expect(body["account_created"]).to eq(true)
        expect(body["redirect_url"]).to end_with("/session/sso_provider?#{payload}")
        expect(cookies[:sso_payload]).to be_blank
      end

      it "does not derive the username from the email when email-based suggestions are off" do
        SiteSetting.enable_random_usernames = true
        SiteSetting.use_email_for_username_and_name_suggestions = false

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.parsed_body["username"]).to match(/\A[A-Z][a-z]+[A-Z][a-z]+\d+\z/)
      end

      it "leaves the suggestion blank when random generation yields nothing" do
        SiteSetting.enable_random_usernames = true
        SiteSetting.use_email_for_username_and_name_suggestions = false
        # Unicode words pass validation while unicode usernames are on, then
        # stop being usable once the site turns them off.
        SiteSetting.unicode_usernames = true
        SiteSetting.random_username_adjectives = "静か"
        SiteSetting.random_username_nouns = "隼"
        SiteSetting.unicode_usernames = false

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.parsed_body["username_required"]).to eq(true)
        expect(response.parsed_body["username"]).to be_nil
        expect(User.find_by_email("newuser@example.com")).to be_nil
      end

      it "derives the username from the email when email-based suggestions are on" do
        SiteSetting.use_email_for_username_and_name_suggestions = true

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.parsed_body["username"]).to eq("newuser")
      end

      it "appends a numeric suffix when the email-derived name is taken" do
        SiteSetting.use_email_for_username_and_name_suggestions = true
        Fabricate(:user, username: "newuser")

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.parsed_body["username"]).to eq("newuser1")
      end

      context "when the email can't produce a username suggestion" do
        let(:login_code) { EmailLoginCode.generate!(email: "----@example.com") }

        it "suggests a random username instead of the generic fallback" do
          SiteSetting.enable_random_usernames = true
          SiteSetting.use_email_for_username_and_name_suggestions = true

          post "/session/login-code/verify.json",
               params: {
                 email: "----@example.com",
                 login_code: code,
               }

          expect(response.parsed_body["username_required"]).to eq(true)
          expect(response.parsed_body["username"]).to match(/\A[A-Z][a-z]+[A-Z][a-z]+\d+\z/)
        end
      end

      it "renders an error when registrations are disabled" do
        SiteSetting.allow_new_registrations = false

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(I18n.t("login.new_registrations_disabled"))
        expect(session[:current_user_id]).to be_nil
      end

      it "renders the account limit error when the request IP has created too many accounts" do
        ip_address = "192.0.2.1"
        SiteSetting.max_new_accounts_per_registration_ip = 2
        2.times { Fabricate(:user, ip_address:, trust_level: TrustLevel[0]) }

        post "/session/login-code/verify.json",
             params: {
               email: "newuser@example.com",
               login_code: code,
               username: "chosen-name",
             },
             env: {
               REMOTE_ADDR: ip_address,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(
          I18n.t(
            "activerecord.errors.models.user.attributes.ip_address.max_new_accounts_per_registration_ip",
          ),
        )
        expect(User.find_by_email("newuser@example.com")).to be_nil
        expect(session[:current_user_id]).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      end

      context "when required signup fields exist" do
        fab!(:user_field)

        it "asks for the fields without consuming the code, then creates the user with them" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["user_fields_required"]).to eq(true)
          expect(session[:current_user_id]).to be_nil
          expect(EmailLoginCode.active.for_email("newuser@example.com")).to be_present

          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 user_fields: {
                   user_field.id.to_s => "Dev",
                 },
               }

          expect(response.parsed_body["username_required"]).to eq(true)
          expect(User.find_by_email("newuser@example.com")).to be_nil
          expect(login_code.reload.consumed_at).to be_nil

          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 user_fields: {
                   user_field.id.to_s => "Dev",
                 },
               }

          new_user = User.find_by_email("newuser@example.com")
          expect(new_user.custom_fields["user_field_#{user_field.id}"]).to eq("Dev")
          expect(session[:current_user_id]).to eq(new_user.id)
        end

        it "renders an error when the required fields are missing" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 user_fields: {
                   "0" => "",
                 },
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(I18n.t("login.missing_user_field"))
          expect(session[:current_user_id]).to be_nil
        end
      end

      context "when a dropdown user field is shown at signup" do
        fab!(:dropdown_field) do
          Fabricate(:user_field, field_type: "dropdown", requirement: "optional").tap do |field|
            field.user_field_options.create!(value: "Engineering")
            field.user_field_options.create!(value: "Sales")
          end
        end

        let(:field_key) { dropdown_field.id.to_s }

        it "ignores a value that is not one of the configured options" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 user_fields: {
                   field_key => "Staff",
                 },
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["account_created"]).to eq(true)
          expect(User.find_by_email("newuser@example.com").user_fields[field_key]).to be_nil
        end

        it "keeps a value that is one of the configured options" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 user_fields: {
                   field_key => "Sales",
                 },
               }

          expect(response.parsed_body["account_created"]).to eq(true)
          expect(User.find_by_email("newuser@example.com").user_fields[field_key]).to eq("Sales")
        end

        context "when the field is required at signup" do
          before { dropdown_field.update!(requirement: "on_signup") }

          it "rejects a value that is not one of the configured options" do
            post "/session/login-code/verify.json",
                 params: {
                   email: "newuser@example.com",
                   login_code: code,
                   username: "chosen-name",
                   user_fields: {
                     field_key => "Staff",
                   },
                 }

            expect(response.parsed_body["error"]).to eq(I18n.t("login.missing_user_field"))
            expect(User.find_by_email("newuser@example.com")).to be_nil
            expect(session[:current_user_id]).to be_nil
            expect(login_code.reload.consumed_at).to be_nil
          end
        end
      end

      context "when a multiselect user field is shown at signup" do
        fab!(:multiselect_field) do
          Fabricate(:user_field, field_type: "multiselect", requirement: "optional").tap do |field|
            field.user_field_options.create!(value: "Axe")
            field.user_field_options.create!(value: "Sword")
          end
        end

        it "keeps only the configured options" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 user_fields: {
                   multiselect_field.id.to_s => %w[Axe Juice Sword],
                 },
               }

          expect(response.parsed_body["account_created"]).to eq(true)
          expect(
            User.find_by_email("newuser@example.com").user_fields[multiselect_field.id.to_s],
          ).to eq(%w[Axe Sword])
        end
      end

      context "when a full name is required at signup" do
        before { SiteSetting.full_name_requirement = "required_at_signup" }

        it "asks for the name without consuming the code, then creates the user with it" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["name_required"]).to eq(true)
          expect(response.parsed_body["user_fields_required"]).to eq(false)
          expect(session[:current_user_id]).to be_nil
          expect(EmailLoginCode.active.for_email("newuser@example.com")).to be_present

          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 name: "Jane Doe",
               }

          expect(response.parsed_body["username_required"]).to eq(true)
          expect(User.find_by_email("newuser@example.com")).to be_nil
          expect(login_code.reload.consumed_at).to be_nil

          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 name: "Jane Doe",
               }

          new_user = User.find_by_email("newuser@example.com")
          expect(new_user.name).to eq("Jane Doe")
          expect(session[:current_user_id]).to eq(new_user.id)
        end

        it "renders the contract errors when the name is too long" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 name: "a" * 256,
               }

          expect(response.status).to eq(400)
          expect(response.parsed_body["errors"].join).to include("Name")
          expect(session[:current_user_id]).to be_nil
          expect(User.find_by_email("newuser@example.com")).to be_nil
        end

        it "asks for the name again when a blank name is submitted" do
          post "/session/login-code/verify.json",
               params: {
                 email: "newuser@example.com",
                 login_code: code,
                 username: "chosen-name",
                 name: "   ",
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["name_required"]).to eq(true)
          expect(session[:current_user_id]).to be_nil
          expect(User.find_by_email("newuser@example.com")).to be_nil
        end
      end
    end

    context "when the user has TOTP enabled" do
      let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }

      it "requires both password removal confirmation and a valid second factor" do
        user.update!(active: false)
        post "/session/login-code/verify.json", params: { email: user.email, login_code: code }
        expect(response.parsed_body).to eq("password_removal_required" => true)

        post "/session/login-code/verify.json",
             params: {
               email: user.email,
               login_code: code,
               confirm_password_removal: true,
             },
             as: :json
        expect(response.parsed_body["second_factor_required"]).to eq(true)
        expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
        expect(login_code.reload.consumed_at).to be_nil
        expect(session[:current_user_id]).to be_nil

        post "/session/login-code/verify.json",
             params: {
               email: user.email,
               login_code: code,
               confirm_password_removal: true,
               second_factor_token: "0000",
               second_factor_method: UserSecondFactor.methods[:totp],
             }
        expect(response.parsed_body["error"]).to eq(I18n.t("login.invalid_second_factor_code"))
        expect(user.reload.confirm_password?("myawesomepassword")).to eq(true)
        expect(login_code.reload.consumed_at).to be_nil
        expect(session[:current_user_id]).to be_nil

        post "/session/login-code/verify.json",
             params: {
               email: user.email,
               login_code: code,
               confirm_password_removal: true,
               second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
               second_factor_method: UserSecondFactor.methods[:totp],
             }
        expect(session[:current_user_id]).to eq(user.id)
        expect(user.reload.confirm_password?("myawesomepassword")).to eq(false)
        expect(login_code.reload.consumed_at).to be_present
      end

      it "requires a second factor without consuming the code" do
        post "/session/login-code/verify.json", params: { email: user.email, login_code: code }

        expect(response.status).to eq(200)
        expect(response.parsed_body["second_factor_required"]).to eq(true)
        expect(response.parsed_body["totp_enabled"]).to eq(true)
        expect(session[:current_user_id]).to be_nil
        expect(EmailLoginCode.active.for_email(user.email)).to contain_exactly(login_code)
      end

      it "logs in with a valid TOTP token" do
        post "/session/login-code/verify.json", params: { email: user.email, login_code: code }
        expect(session[:current_user_id]).to be_nil

        post "/session/login-code/verify.json",
             params: {
               email: user.email,
               login_code: code,
               second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
               second_factor_method: UserSecondFactor.methods[:totp],
             }

        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to eq(user.id)
      end

      it "rejects an invalid TOTP token" do
        post "/session/login-code/verify.json",
             params: {
               email: user.email,
               login_code: code,
               second_factor_token: "0000",
               second_factor_method: UserSecondFactor.methods[:totp],
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(I18n.t("login.invalid_second_factor_code"))
        expect(session[:current_user_id]).to be_nil
      end
    end
  end
end
