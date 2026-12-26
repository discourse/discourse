# frozen_string_literal: true

require "rotp"

RSpec.describe SessionController do
  let(:user) { Fabricate(:user) }
  let(:email_token) { Fabricate(:email_token, user: user) }

  fab!(:admin)
  let(:admin_email_token) { Fabricate(:email_token, user: admin) }

  shared_examples "failed to continue local login" do
    it "returns a forbidden response" do
      expect(response).not_to be_successful
      expect(response.status).to eq(403)
    end
  end

  before { SiteSetting.hide_email_address_taken = false }

  describe "#create" do
    shared_examples "a rejected non-string JSON password" do |password|
      it "rejects a non-string JSON password #{password.inspect} without logging in" do
        EmailToken.confirm(email_token.token)
        user.update!(password: password.to_s) if password.is_a?(Numeric)

        post "/session.json", params: { login: user.username, password: }, as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("login.incorrect_username_email_or_password"),
        )
        expect(session[:current_user_id]).to be_nil
      end
    end

    shared_examples "a rejected missing or empty JSON password" do |password|
      it "rejects a missing or empty JSON password #{password.inspect} with a bad request" do
        post "/session.json", params: { login: user.username, password: }, as: :json

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to be_present
        expect(session[:current_user_id]).to be_nil
      end
    end

    include_examples "a rejected non-string JSON password", { value: "myawesomepassword" }
    include_examples "a rejected non-string JSON password", ["myawesomepassword"]
    include_examples "a rejected non-string JSON password", 719_384_625_018
    include_examples "a rejected non-string JSON password", 719_384_625.5
    include_examples "a rejected non-string JSON password", true
    include_examples "a rejected non-string JSON password", false

    include_examples "a rejected missing or empty JSON password", nil
    include_examples "a rejected missing or empty JSON password", {}
    include_examples "a rejected missing or empty JSON password", []

    context "when read only mode" do
      before do
        Discourse.enable_readonly_mode
        EmailToken.confirm(email_token.token)
        EmailToken.confirm(admin_email_token.token)
      end

      it "prevents login by regular users" do
        post "/session.json", params: { login: user.username, password: "myawesomepassword" }
        expect(response.status).not_to eq(200)
      end

      it "prevents login by admins" do
        post "/session.json", params: { login: admin.username, password: "myawesomepassword" }
        expect(response.status).not_to eq(200)
      end
    end

    context "when in staff writes only mode" do
      before do
        Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY)
        EmailToken.confirm(email_token.token)
        EmailToken.confirm(admin_email_token.token)
      end

      it "allows admin login" do
        post "/session.json", params: { login: admin.username, password: "myawesomepassword" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
      end

      it "prevents login by regular users" do
        post "/session.json", params: { login: user.username, password: "myawesomepassword" }
        expect(response.status).not_to eq(200)
      end
    end

    context "when local login is disabled" do
      before do
        SiteSetting.enable_local_logins = false

        post "/session.json", params: { login: user.username, password: "myawesomepassword" }
      end

      it_behaves_like "failed to continue local login"
    end

    context "when SSO is enabled" do
      before do
        SiteSetting.discourse_connect_url = "https://www.example.com/sso"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true

        post "/session.json", params: { login: user.username, password: "myawesomepassword" }
      end

      it_behaves_like "failed to continue local login"
    end

    context "when local login via email is disabled" do
      before do
        SiteSetting.enable_local_logins_via_email = false
        EmailToken.confirm(email_token.token)
      end

      it "doesn't matter, logs in correctly" do
        post "/session.json", params: { login: user.username, password: "myawesomepassword" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
      end
    end

    context "when email is confirmed" do
      before { EmailToken.confirm(email_token.token) }

      it "raises an error when the login isn't present" do
        post "/session.json"
        expect(response.status).to eq(400)
      end

      describe "invalid password" do
        it "returns an error for an invalid password" do
          post "/session.json", params: { login: user.username, password: "sssss" }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(
            I18n.t("login.incorrect_username_email_or_password"),
          )
        end

        it "returns an error for an overlong password" do
          User.any_instance.expects(:confirm_password?).never
          post "/session.json",
               params: {
                 login: user.username,
                 password: ("s" * (User.max_password_length + 1)),
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(
            I18n.t("login.incorrect_username_email_or_password"),
          )
        end
      end

      describe "suspended user" do
        it "returns the suspension error" do
          user.suspended_till = 2.days.from_now
          user.suspended_at = Time.now
          user.save!
          StaffActionLogger.new(user).log_user_suspend(user, "<strike>banned</strike>")

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          expected_message =
            I18n.t(
              "login.suspended_with_reason",
              date: I18n.l(user.suspended_till, format: :date_only),
              reason: Rack::Utils.escape_html(user.suspend_reason),
            )
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(expected_message)
        end

        it "when suspended forever should return an error without suspended till date" do
          user.suspended_till = 101.years.from_now
          user.suspended_at = Time.now
          user.save!
          StaffActionLogger.new(user).log_user_suspend(user, "<strike>banned</strike>")

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          expected_message =
            I18n.t(
              "login.suspended_with_reason_forever",
              reason: Rack::Utils.escape_html(user.suspend_reason),
            )
          expect(response.parsed_body["error"]).to eq(expected_message)
        end
      end

      describe "deactivated user" do
        it "returns the activation error" do
          user.active = false
          user.save!

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(I18n.t("login.not_activated"))
        end
      end

      describe "success by username and password" do
        it "logs in correctly" do
          events =
            DiscourseEvent.track_events do
              post "/session.json", params: { login: user.username, password: "myawesomepassword" }
            end

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          expect(events.map { |event| event[:event_name] }).to contain_exactly(
            :user_logged_in,
            :user_first_logged_in,
          )

          user.reload

          expect(session[:current_user_id]).to eq(user.id)
          expect(user.user_auth_tokens.count).to eq(1)
          expect(user.user_auth_tokens.last.authenticated_with_oauth).to be false
          unhashed_token = decrypt_auth_cookie(cookies[:_t])[:token]
          expect(UserAuthToken.hash_token(unhashed_token)).to eq(
            user.user_auth_tokens.first.auth_token,
          )

          get "/u/trusted-session.json"
          expect(response.parsed_body["success"]).to eq("OK")
        end

        it "logs in a user with a passkey and no 2FA when default second_factor_method is submitted" do
          Fabricate(:passkey_with_random_credential, user: user)

          post "/session.json",
               params: {
                 login: user.username,
                 password: "myawesomepassword",
                 second_factor_method: UserSecondFactor.methods[:totp],
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          expect(session[:current_user_id]).to eq(user.id)
        end

        context "when timezone param is provided" do
          let(:user) { Fabricate(:user, timezone: nil) }

          it "sets the user_option timezone for the user" do
            post "/session.json",
                 params: {
                   login: user.username,
                   password: "myawesomepassword",
                   timezone: "Australia/Melbourne",
                 }
            expect(response.status).to eq(200)
            expect(response.parsed_body["error"]).not_to be_present
            expect(user.reload.user_option.timezone).to eq("Australia/Melbourne")
          end
        end
      end

      describe "when user's password has been marked as expired" do
        before { RateLimiter.enable }

        it "returns the expired-password error" do
          UserPasswordExpirer.expire_user_password(user)
          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq("expired")
          expect(response.parsed_body["reason"]).to eq("expired")
          expect(session[:current_user_id]).to eq(nil)
        end
      end

      context "when a user has security key-only 2FA login" do
        let!(:user_security_key) do
          Fabricate(
            :user_security_key,
            user: user,
            credential_id: valid_security_key_data[:credential_id],
            public_key: valid_security_key_data[:public_key],
          )
        end

        before do
          DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")

          # store challenge in server session by failing login once
          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          server_session[
            DiscourseWebauthn.session_challenge_key(user)
          ] = valid_security_key_challenge_data[:challenge]
        end

        context "when the security key params are blank and a random second factor token is provided" do
          it "shows an error message and denies login" do
            post "/session.json",
                 params: {
                   login: user.username,
                   password: "myawesomepassword",
                   second_factor_token: "99999999",
                   second_factor_method: UserSecondFactor.methods[:security_key],
                 }

            expect(response.status).to eq(200)
            expect(session[:current_user_id]).to eq(nil)
            response_body = response.parsed_body
            expect(response_body["failed"]).to eq("FAILED")
            expect(response_body["error"]).to eq(
              I18n.t("webauthn.validation.malformed_public_key_credential_error"),
            )
          end
        end

        context "when the security key params are invalid" do
          it "shows an error message and denies login" do
            post "/session.json",
                 params: {
                   login: user.username,
                   password: "myawesomepassword",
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
            post "/session.json",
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

            post "/session.json",
                 params: {
                   login: user.username,
                   password: "myawesomepassword",
                   second_factor_token: valid_security_key_auth_post_data,
                   second_factor_method: UserSecondFactor.methods[:security_key],
                 }

            expect(response.parsed_body["error"]).to eq(
              I18n.t("webauthn.validation.challenge_mismatch_error"),
            )
          end
        end

        context "when the security key is disabled in the background by the user and TOTP is enabled" do
          before do
            user_security_key.destroy!
            Fabricate(:user_second_factor_totp, user: user)
          end

          it "shows an error message and denies login" do
            post "/session.json",
                 params: {
                   login: user.username,
                   password: "myawesomepassword",
                   second_factor_token: valid_security_key_auth_post_data,
                   second_factor_method: UserSecondFactor.methods[:security_key],
                 }

            expect(response.status).to eq(200)
            expect(session[:current_user_id]).to eq(nil)
            response_body = response.parsed_body
            expect(response_body["failed"]).to eq("FAILED")
            expect(response.parsed_body["error"]).to eq(
              I18n.t("login.not_enabled_second_factor_method"),
            )
          end
        end
      end

      context "when user has TOTP-only 2FA login" do
        let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }
        let!(:user_second_factor_backup) { Fabricate(:user_second_factor_backup, user: user) }

        describe "when second factor token is missing" do
          it "returns the missing-second-factor error" do
            post "/session.json", params: { login: user.username, password: "myawesomepassword" }

            expect(response.status).to eq(200)
            expect(response.parsed_body["error"]).to eq(
              I18n.t("login.invalid_second_factor_method"),
            )
          end
        end

        describe "when second factor token is invalid" do
          context "when using totp method" do
            it "returns the invalid-TOTP error" do
              post "/session.json",
                   params: {
                     login: user.username,
                     password: "myawesomepassword",
                     second_factor_token: "00000000",
                     second_factor_method: UserSecondFactor.methods[:totp],
                   }

              expect(response.status).to eq(200)
              expect(response.parsed_body["error"]).to eq(
                I18n.t("login.invalid_second_factor_code"),
              )
            end
          end

          context "when using backup code method" do
            it "returns the invalid-backup-code error" do
              post "/session.json",
                   params: {
                     login: user.username,
                     password: "myawesomepassword",
                     second_factor_token: "00000000",
                     second_factor_method: UserSecondFactor.methods[:backup_codes],
                   }

              expect(response.status).to eq(200)
              expect(response.parsed_body["error"]).to eq(
                I18n.t("login.invalid_second_factor_code"),
              )
            end
          end
        end

        describe "when second factor token is valid" do
          context "when using totp method" do
            it "logs the user in with TOTP" do
              post "/session.json",
                   params: {
                     login: user.username,
                     password: "myawesomepassword",
                     second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
                     second_factor_method: UserSecondFactor.methods[:totp],
                   }
              expect(response.status).to eq(200)
              expect(response.parsed_body["error"]).not_to be_present
              user.reload

              expect(session[:current_user_id]).to eq(user.id)
              expect(user.user_auth_tokens.count).to eq(1)

              unhashed_token = decrypt_auth_cookie(cookies[:_t])[:token]
              expect(UserAuthToken.hash_token(unhashed_token)).to eq(
                user.user_auth_tokens.first.auth_token,
              )
            end

            it "does not log in a second client that replays the same token" do
              freeze_time(Time.zone.parse("2026-11-06 12:00:05")) do
                params = {
                  login: user.username,
                  password: "myawesomepassword",
                  second_factor_token:
                    ROTP::TOTP.new(user_second_factor.data).at(Time.zone.now + 30),
                  second_factor_method: UserSecondFactor.methods[:totp],
                }

                post "/session.json", params: params
                expect(session[:current_user_id]).to eq(user.id)

                reset!

                post "/session.json", params: params

                expect(response.status).to eq(200)
                expect(response.parsed_body["error"]).to eq(
                  I18n.t("login.invalid_second_factor_code"),
                )
                expect(session[:current_user_id]).to be_nil
                expect(response.cookies["_t"]).to be_blank
                expect(UserAuthToken.where(user: user).count).to eq(1)
              end
            end
          end

          context "when using backup code method" do
            it "logs the user in with a backup code" do
              post "/session.json",
                   params: {
                     login: user.username,
                     password: "myawesomepassword",
                     second_factor_token: "iAmValidBackupCode",
                     second_factor_method: UserSecondFactor.methods[:backup_codes],
                   }
              expect(response.status).to eq(200)
              expect(response.parsed_body["error"]).not_to be_present
              user.reload

              expect(session[:current_user_id]).to eq(user.id)
              expect(user.user_auth_tokens.count).to eq(1)

              unhashed_token = decrypt_auth_cookie(cookies[:_t])[:token]
              expect(UserAuthToken.hash_token(unhashed_token)).to eq(
                user.user_auth_tokens.first.auth_token,
              )
            end
          end
        end
      end

      describe "with a blocked IP" do
        it "doesn't log in" do
          ScreenedIpAddress.all.destroy_all
          get "/"
          _screened_ip = Fabricate(:screened_ip_address, ip_address: request.remote_ip)
          post "/session.json",
               params: {
                 login: "@" + user.username,
                 password: "myawesomepassword",
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to be_present
          user.reload

          expect(session[:current_user_id]).to be_nil
        end
      end

      describe "strips leading @ symbol" do
        it "sets a session id" do
          post "/session.json",
               params: {
                 login: "@" + user.username,
                 password: "myawesomepassword",
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          user.reload

          expect(session[:current_user_id]).to eq(user.id)
        end
      end

      describe "also allow login by email" do
        it "sets a session id" do
          post "/session.json", params: { login: user.email, password: "myawesomepassword" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          expect(session[:current_user_id]).to eq(user.id)
        end
      end

      context "when login has leading and trailing space" do
        let(:username) { " #{user.username} " }
        let(:email) { " #{user.email} " }

        it "strips spaces from the username" do
          post "/session.json", params: { login: username, password: "myawesomepassword" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
        end

        it "strips spaces from the email" do
          post "/session.json", params: { login: email, password: "myawesomepassword" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
        end
      end

      describe "when the site requires approval of users" do
        before { SiteSetting.must_approve_users = true }

        context "with an unapproved user" do
          before do
            user.update_columns(approved: false)
            post "/session.json", params: { login: user.email, password: "myawesomepassword" }
          end

          it "doesn't log in the user" do
            expect(response.status).to eq(200)
            expect(response.parsed_body["error"]).to be_present
            expect(session[:current_user_id]).to be_blank
          end

          it "shows the 'not approved' error message" do
            expect(response.status).to eq(200)
            expect(response.parsed_body["error"]).to eq(I18n.t("login.not_approved"))
          end
        end

        context "with an unapproved user who is an admin" do
          it "sets a session id" do
            user.admin = true
            user.save!

            post "/session.json", params: { login: user.email, password: "myawesomepassword" }
            expect(response.status).to eq(200)
            expect(response.parsed_body["error"]).not_to be_present
            expect(session[:current_user_id]).to eq(user.id)
          end
        end
      end

      context "when admins are restricted by ip address" do
        before do
          SiteSetting.use_admin_ip_allowlist = true
          ScreenedIpAddress.all.destroy_all
        end

        it "is successful for admin at the ip address" do
          get "/"
          Fabricate(
            :screened_ip_address,
            ip_address: request.remote_ip,
            action_type: ScreenedIpAddress.actions[:allow_admin],
          )

          user.admin = true
          user.save!

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          expect(session[:current_user_id]).to eq(user.id)
        end

        it "returns an error for admin not at the ip address" do
          Fabricate(
            :screened_ip_address,
            ip_address: "111.234.23.11",
            action_type: ScreenedIpAddress.actions[:allow_admin],
          )
          user.admin = true
          user.save!

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to be_present
          expect(session[:current_user_id]).not_to eq(user.id)
        end

        it "is successful for non-admin not at the ip address" do
          Fabricate(
            :screened_ip_address,
            ip_address: "111.234.23.11",
            action_type: ScreenedIpAddress.actions[:allow_admin],
          )
          user.admin = false
          user.save!

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          expect(session[:current_user_id]).to eq(user.id)
        end
      end
    end

    context "when email has not been confirmed" do
      def post_login
        post "/session.json", params: { login: user.email, password: "myawesomepassword" }
      end

      it "doesn't log in the user" do
        post_login
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to be_present
        expect(session[:current_user_id]).to be_blank
      end

      it "shows the 'not activated' error message" do
        post_login
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).to eq(I18n.t "login.not_activated")
      end

      context "when the 'must approve users' site setting is enabled" do
        before { SiteSetting.must_approve_users = true }

        it "shows the 'not approved' error message" do
          post_login
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(I18n.t "login.not_approved")
        end
      end
    end

    context "when rate limited" do
      before { RateLimiter.enable }

      it "rate limits login" do
        SiteSetting.max_logins_per_ip_per_hour = 2
        EmailToken.confirm(email_token.token)

        2.times do
          post "/session.json", params: { login: user.username, password: "myawesomepassword" }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
        end

        post "/session.json", params: { login: user.username, password: "myawesomepassword" }

        expect(response.status).to eq(429)
        json = response.parsed_body
        expect(json["error_type"]).to eq("rate_limit")
      end

      it "rate limits second factor attempts by IP" do
        6.times do |x|
          post "/session.json",
               params: {
                 login: "#{user.username}#{x}",
                 password: "myawesomepassword",
                 second_factor_token: "000000",
                 second_factor_method: UserSecondFactor.methods[:totp],
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to be_present
        end

        post "/session.json",
             params: {
               login: user.username,
               password: "myawesomepassword",
               second_factor_token: "000000",
               second_factor_method: UserSecondFactor.methods[:totp],
             }

        expect(response.status).to eq(429)
        json = response.parsed_body
        expect(json["error_type"]).to eq("rate_limit")
      end

      it "rate limits second factor attempts by login" do
        EmailToken.confirm(email_token.token)

        6.times do |x|
          post "/session.json",
               params: {
                 login: user.username,
                 password: "myawesomepassword",
                 second_factor_token: "000000",
                 second_factor_method: UserSecondFactor.methods[:totp],
               },
               env: {
                 REMOTE_ADDR: "1.2.3.#{x}",
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
        end

        [
          user.username + " ",
          user.username.capitalize,
          user.username,
        ].each_with_index do |username, x|
          post "/session.json",
               params: {
                 login: username,
                 password: "myawesomepassword",
                 second_factor_token: "000000",
                 second_factor_method: UserSecondFactor.methods[:totp],
               },
               env: {
                 REMOTE_ADDR: "1.2.4.#{x}",
               }

          expect(response.status).to eq(429)
          json = response.parsed_body
          expect(json["error_type"]).to eq("rate_limit")
        end
      end

      it "does not count second factor attempts by an IP-shaped username toward that IP" do
        EmailToken.confirm(email_token.token)
        ip_named_user = Fabricate(:user, username: "1.2.3.4", password: "myawesomepassword")

        6.times do
          post "/session.json",
               params: {
                 login: ip_named_user.username,
                 password: "myawesomepassword",
                 second_factor_token: "000000",
                 second_factor_method: UserSecondFactor.methods[:totp],
               },
               env: {
                 REMOTE_ADDR: "5.6.7.8",
               }
        end

        post "/session.json",
             params: {
               login: user.username,
               password: "myawesomepassword",
               second_factor_token: "000000",
               second_factor_method: UserSecondFactor.methods[:totp],
             },
             env: {
               REMOTE_ADDR: "1.2.3.4",
             }

        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to eq(user.id)
      end

      it "does not count wrong-password attempts toward the per-account second factor rate limit" do
        EmailToken.confirm(email_token.token)
        user_second_factor = Fabricate(:user_second_factor_totp, user: user)

        wrong_password_params = {
          login: user.username,
          password: "wrongpassword",
          second_factor_token: "000000",
          second_factor_method: UserSecondFactor.methods[:totp],
        }

        6.times do
          post "/session.json", params: wrong_password_params, env: { REMOTE_ADDR: "1.2.3.4" }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(
            I18n.t("login.incorrect_username_email_or_password"),
          )
        end

        post "/session.json", params: wrong_password_params, env: { REMOTE_ADDR: "1.2.3.4" }

        expect(response.status).to eq(429)
        expect(response.parsed_body["error_type"]).to eq("rate_limit")

        post "/session.json",
             params: {
               login: user.username,
               password: "myawesomepassword",
               second_factor_token: ROTP::TOTP.new(user_second_factor.data).now,
               second_factor_method: UserSecondFactor.methods[:totp],
             },
             env: {
               REMOTE_ADDR: "5.6.7.8",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        expect(session[:current_user_id]).to eq(user.id)
      end
    end
  end

  describe "#destroy" do
    def account_created_data
      get "/u/account-created"
      preloaded = Nokogiri.HTML5(response.body).at_css("script#data-preloaded").text
      JSON.parse(JSON.parse(preloaded)["accountCreated"])
    end

    it "removes the session variable and the auth token cookies" do
      user = sign_in(Fabricate(:user))
      delete "/session/#{user.username}.json"

      expect(response.status).to eq(302)
      expect(session[:current_user_id]).to be_blank
      expect(response.cookies["_t"]).to be_blank
    end

    it "clears the cookie session so the next visitor of the browser cannot read the previous user's account" do
      user = create_user
      previous_session_cookie = cookies["_forum_session"]
      expect(previous_session_cookie).to be_present

      expect(account_created_data["email"]).to eq(user.email)

      delete "/session/#{user.username}.json"
      expect(response.status).to eq(302)
      expect(cookies["_forum_session"]).not_to eq(previous_session_cookie)

      expect(account_created_data.keys).not_to include("username", "email")
      expect(response.body).not_to include(user.email)

      put "/u/update-activation-email",
          params: {
            email: "new-owner@example.com",
          },
          headers: {
            "Accept" => "application/json",
          },
          xhr: true
      expect(response.status).to eq(403)
      expect(user.reload.email).not_to eq("new-owner@example.com")
    end

    it "returns the redirect URL in the body for XHR requests" do
      user = sign_in(Fabricate(:user))
      delete "/session/#{user.username}.json", xhr: true

      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).not_to be_present
      expect(session[:current_user_id]).to be_blank
      expect(response.cookies["_t"]).to be_blank

      expect(response.parsed_body["redirect_url"]).to eq("/")
    end

    it "redirects to /login-required when SSO and login_required" do
      SiteSetting.discourse_connect_url = "https://example.com/sso"
      SiteSetting.discourse_connect_secret = "x" * 10
      SiteSetting.enable_discourse_connect = true

      user = sign_in(Fabricate(:user))
      delete "/session/#{user.username}.json", xhr: true
      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).not_to be_present
      expect(response.parsed_body["redirect_url"]).to eq("/")

      SiteSetting.login_required = true
      user = sign_in(Fabricate(:user))
      delete "/session/#{user.username}.json", xhr: true
      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).not_to be_present
      expect(response.parsed_body["redirect_url"]).to eq("/login-required")
    end

    it "allows plugins to manipulate redirect URL" do
      callback = ->(data) { data[:redirect_url] = "/myredirect/#{data[:user].username}" }

      DiscourseEvent.on(:before_session_destroy, &callback)

      user = sign_in(Fabricate(:user))
      delete "/session/#{user.username}.json", xhr: true

      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).not_to be_present
      expect(response.parsed_body["redirect_url"]).to eq("/myredirect/#{user.username}")
    ensure
      DiscourseEvent.off(:before_session_destroy, &callback)
    end

    it "includes ip and user agent in the before_session_destroy event params" do
      callback_params = {}
      callback = ->(data) { callback_params = data }

      DiscourseEvent.on(:before_session_destroy, &callback)

      user = sign_in(Fabricate(:user))
      delete "/session/#{user.username}.json",
             xhr: true,
             headers: {
               HTTP_USER_AGENT: "AwesomeBrowser",
             }

      expect(callback_params[:user_agent]).to eq("AwesomeBrowser")
      expect(callback_params[:client_ip]).to eq("127.0.0.1")
    ensure
      DiscourseEvent.off(:before_session_destroy, &callback)
    end

    context "with return_url parameter" do
      it "rejects absolute external URLs" do
        user = sign_in(Fabricate(:user))
        delete "/session/#{user.username}.json",
               params: {
                 return_url: "https://evil.com/phishing",
               },
               xhr: true

        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_url"]).to eq("/")
      end

      it "rejects protocol-relative URLs" do
        user = sign_in(Fabricate(:user))
        delete "/session/#{user.username}.json",
               params: {
                 return_url: "//evil.com/phishing",
               },
               xhr: true

        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_url"]).to eq("/")
      end

      it "rejects backslash variants that browsers may normalize to protocol-relative" do
        user = sign_in(Fabricate(:user))
        delete "/session/#{user.username}.json", params: { return_url: "/\\evil.com" }, xhr: true

        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_url"]).to eq("/")
      end

      it "rejects javascript: scheme URLs" do
        user = sign_in(Fabricate(:user))
        delete "/session/#{user.username}.json",
               params: {
                 return_url: "javascript:alert(1)",
               },
               xhr: true

        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_url"]).to eq("/")
      end

      it "rejects external URLs for non-XHR requests" do
        user = sign_in(Fabricate(:user))
        delete "/session/#{user.username}.json", params: { return_url: "https://evil.com/phishing" }

        expect(response.status).to eq(302)
        expect(response.location).to eq("http://test.localhost/")
      end

      it "allows valid relative paths" do
        user = sign_in(Fabricate(:user))
        delete "/session/#{user.username}.json",
               params: {
                 return_url: "/t/some-topic/123",
               },
               xhr: true

        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_url"]).to eq("/t/some-topic/123")
      end

      it "allows bare root path and takes precedence over logout_redirect" do
        SiteSetting.logout_redirect = "/login"

        user = sign_in(Fabricate(:user))
        delete "/session/#{user.username}.json", params: { return_url: "/" }, xhr: true

        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_url"]).to eq("/")
      end
    end
  end

  describe "#one_time_password" do
    def store_otp(token, user)
      Discourse.redis.setex "otp_#{token}", 10.minutes, user.one_time_password_payload
    end

    context "with missing token" do
      it "returns the right response" do
        get "/session/otp"
        expect(response.status).to eq(404)
      end
    end

    context "with invalid token" do
      it "returns the right response" do
        get "/session/otp/asd1231dasd123"

        expect(response.status).to eq(404)

        post "/session/otp/asd1231dasd123"

        expect(response.status).to eq(404)
      end

      context "when token is valid" do
        it "displays the one-time-password form" do
          token = SecureRandom.hex
          store_otp(token, user)

          get "/session/otp/#{token}"

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
          expect(response.body).to include(
            I18n.t("user_api_key.otp_confirmation.logging_in_as", username: user.username),
          )
          expect(Discourse.redis.get("otp_#{token}")).to be_present

          expect(session[:current_user_id]).to eq(nil)
        end

        it "redirects an already logged-in user" do
          sign_in(user)
          token = SecureRandom.hex
          store_otp(token, user)

          get "/session/otp/#{token}"
          expect(response.status).to eq(302)

          expect(Discourse.redis.get("otp_#{token}")).to eq(nil)
          expect(session[:current_user_id]).to eq(user.id)
        end

        it "authenticates the user and deletes the token" do
          user = Fabricate(:user)

          get "/session/current.json"
          expect(response.status).to eq(404)

          token = SecureRandom.hex
          store_otp(token, user)

          post "/session/otp/#{token}"

          expect(response.status).to eq(302)
          expect(response).to redirect_to("/")
          expect(Discourse.redis.get("otp_#{token}")).to eq(nil)

          get "/session/current.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
        end

        it "rejects a token issued before the password changed" do
          token = SecureRandom.hex
          store_otp(token, user)
          user.update!(password: "a-new-secure-password")

          post "/session/otp/#{token}"

          expect(response.status).to eq(200)
          expect(response.body).to include(I18n.t("user_api_key.invalid_token"))
          expect(session[:current_user_id]).to be_blank
        end

        it "rejects the token when the password changes while it is being redeemed" do
          token = SecureRandom.hex
          store_otp(token, user)
          allow_any_instance_of(SessionController).to receive(
            :login_error_check,
          ).and_wrap_original do |original, *args|
            user.reload.update!(password: "a-new-secure-password")
            original.call(*args)
          end

          post "/session/otp/#{token}"

          expect(response.body).to include(I18n.t("user_api_key.invalid_token"))
          expect(session[:current_user_id]).to be_blank
        end

        it "rejects a token stored in the legacy username format" do
          token = SecureRandom.hex
          Discourse.redis.setex "otp_#{token}", 10.minutes, user.username

          post "/session/otp/#{token}"

          expect(response.body).to include(I18n.t("user_api_key.invalid_token"))
          expect(session[:current_user_id]).to be_blank
        end

        context "when the admin IP allowlist is enabled" do
          let(:token) { SecureRandom.hex }

          before do
            SiteSetting.use_admin_ip_allowlist = true
            ScreenedIpAddress.all.destroy_all
            Fabricate(
              :screened_ip_address,
              ip_address: "198.51.100.7",
              action_type: ScreenedIpAddress.actions[:allow_admin],
            )
            store_otp(token, admin)
          end

          it "does not log in the admin from an IP outside the allowlist" do
            post "/session/otp/#{token}", headers: { "REMOTE_ADDR" => "203.0.113.9" }

            expect(response.status).to eq(200)
            expect(CGI.unescapeHTML(response.body)).to include(
              I18n.t("login.admin_not_allowed_from_ip_address", username: admin.username),
            )
            expect(session[:current_user_id]).to be_blank
            expect(Discourse.redis.get("otp_#{token}")).to be_present
          end

          it "logs in the admin from an IP inside the allowlist" do
            post "/session/otp/#{token}", headers: { "REMOTE_ADDR" => "198.51.100.7" }

            expect(response.status).to eq(302)
            expect(session[:current_user_id]).to eq(admin.id)
            expect(Discourse.redis.get("otp_#{token}")).to be_nil
          end
        end
      end
    end
  end

  describe "#forgot_password" do
    before { SiteSetting.enable_local_logins_via_code = false }

    context "when email codes are enabled" do
      before { SiteSetting.enable_local_logins_via_code = true }

      it "sends a password reset code to the primary email for usernames and secondary emails" do
        secondary_email = Fabricate(:secondary_email, user: user)

        [user.username, secondary_email.email].each do |login|
          expect_enqueued_with(
            job: :send_email_login_code,
            args: {
              to_address: user.email,
              password_reset: true,
            },
          ) { post "/session/forgot_password.json", params: { login: } }

          expect(response.status).to eq(200)
          expect(response.parsed_body).to include("email_code" => true, "user_found" => true)
          expect(EmailLoginCode.for_email(user.email).count).to eq(1)
          expect(user.email_tokens.where(scope: EmailToken.scopes[:password_reset])).to be_empty
        end
      end

      it "expires existing password reset and unscoped email tokens when sending a code" do
        reset_token = Fabricate(:email_token, user: user, scope: EmailToken.scopes[:password_reset])
        unscoped_token = Fabricate(:email_token, user: user)
        login_token = Fabricate(:email_token, user: user, scope: EmailToken.scopes[:email_login])
        other_user_token = Fabricate(:email_token, scope: EmailToken.scopes[:password_reset])
        unscoped_token.update_column(:scope, nil)

        post "/session/forgot_password.json", params: { login: user.email }

        expect(response.status).to eq(200)
        expect(response.parsed_body["email_code"]).to eq(true)
        expect(reset_token.reload).to be_expired
        expect(unscoped_token.reload).to be_expired
        expect(login_token.reload).not_to be_expired
        expect(other_user_token.reload).not_to be_expired
      end

      it "sends a code when a logged-in user resets their own password" do
        sign_in(user)

        expect_enqueued_with(
          job: :send_email_login_code,
          args: {
            to_address: user.email,
            password_reset: true,
          },
        ) { post "/session/forgot_password.json", params: { login: user.email } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["email_code"]).to eq(true)
      end

      it "sends a link when staff reset another user's password" do
        sign_in(admin)

        expect_enqueued_with(
          job: :critical_user_email,
          args: {
            type: "forgot_password",
            user_id: user.id,
          },
        ) { post "/session/forgot_password.json", params: { login: user.email } }

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("email_code")
        expect(EmailLoginCode.password_reset.for_email(user.email)).to be_empty
      end

      it "returns the same response for unknown emails when account existence is hidden" do
        SiteSetting.hide_email_address_taken = true
        post "/session/forgot_password.json", params: { login: user.email }
        known_response = response.parsed_body

        expect_not_enqueued_with(job: :send_email_login_code) do
          post "/session/forgot_password.json", params: { login: "unknown@example.com" }
        end

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(known_response)
        expect(response.parsed_body).to include("email_code" => true)
        expect(response.parsed_body).not_to have_key("user_found")
      end

      it "preserves password reset request rate limits" do
        RateLimiter.enable

        3.times { post "/session/forgot_password.json", params: { login: user.email } }
        post "/session/forgot_password.json", params: { login: user.email }

        expect(response.status).to eq(422)
      end
    end

    context "when hide_email_address_taken is set" do
      before { SiteSetting.hide_email_address_taken = true }

      it "denies for username" do
        post "/session/forgot_password.json", params: { login: user.username }

        expect(response.status).to eq(400)
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
      end

      it "allows for username when staff" do
        sign_in(Fabricate(:admin))

        post "/session/forgot_password.json", params: { login: user.username }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
      end

      it "allows for email" do
        post "/session/forgot_password.json", params: { login: user.email }

        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
      end
    end

    it "raises an error without a username parameter" do
      post "/session/forgot_password.json"
      expect(response.status).to eq(400)
    end

    it "screens blocked IP addresses" do
      ScreenedIpAddress.create!(
        ip_address: "100.0.0.1",
        action_type: ScreenedIpAddress.actions[:block],
      )

      post "/session/forgot_password.json",
           params: {
             login: "made_up",
           },
           headers: {
             "REMOTE_ADDR" => "100.0.0.1",
           }

      expect(response.parsed_body).to eq(
        { "errors" => [I18n.t("login.reset_not_allowed_from_ip_address")] },
      )
    end

    describe "rate limiting" do
      before { RateLimiter.enable }

      it "applies the same daily limit to known and unknown emails across IP addresses" do
        SiteSetting.hide_email_address_taken = true
        known_email = Fabricate(:user).email
        freeze_time

        7.times do |attempt|
          responses =
            [known_email, "unknown@example.com"].map do |login|
              post "/session/forgot_password.json",
                   params: {
                     login: attempt.odd? ? login.upcase : login,
                   },
                   headers: {
                     "REMOTE_ADDR" => "10.0.0.#{attempt + 1}",
                   }
              [response.status, response.parsed_body]
            end

          expect(responses.first).to eq(responses.last)
          expect(responses.first.first).to eq(attempt < 6 ? 200 : 422)
        end
      end

      it "silently limits account delivery through another login" do
        SiteSetting.hide_email_address_taken = true
        SiteSetting.enable_local_logins_via_code = true
        secondary_email = Fabricate(:secondary_email, user: user).email
        freeze_time

        limit =
          RateLimiter.new(
            nil,
            "forgot-password-login-day-#{user.username}",
            SessionController::FORGOT_PASSWORD_EMAIL_LIMIT_PER_DAY,
            1.day,
          )
        limit.max.times { limit.performed! }

        responses =
          [secondary_email, "unknown@example.com"].map do |login|
            post "/session/forgot_password.json", params: { login: }
            [response.status, response.parsed_body]
          end

        expect(responses.first).to eq(responses.last)
        expect(response.status).to eq(200)
        expect(Jobs::SendEmailLoginCode.jobs).to be_empty
      end

      it "delivers reset mail during Redis read-only failover" do
        SiteSetting.hide_email_address_taken = true
        SiteSetting.enable_local_logins_via_code = true
        allow(RateLimiter::PERFORM_LUA).to receive(:eval).and_raise(Redis::ReadOnlyError)

        expect_enqueued_with(job: :send_email_login_code) do
          post "/session/forgot_password.json", params: { login: user.email }
        end
        expect(response.status).to eq(200)
      end

      it "reports the account delivery limit to staff when account existence is hidden" do
        SiteSetting.hide_email_address_taken = true
        sign_in(admin)
        secondary_email = Fabricate(:secondary_email, user: user).email
        freeze_time

        limit =
          RateLimiter.new(
            nil,
            "forgot-password-login-day-#{user.username}",
            SessionController::FORGOT_PASSWORD_EMAIL_LIMIT_PER_DAY,
            1.day,
          )
        limit.max.times { limit.performed! }

        post "/session/forgot_password.json", params: { login: secondary_email }
        expect(response.status).to eq(422)
        expect(Jobs::CriticalUserEmail.jobs).to be_empty
      end

      it "rate-limits repeated password-reset requests" do
        user = Fabricate(:user)

        3.times do
          post "/session/forgot_password.json", params: { login: user.username }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
        end

        post "/session/forgot_password.json", params: { login: user.username }
        expect(response.status).to eq(422)

        3.times do
          post "/session/forgot_password.json",
               params: {
                 login: user.username,
               },
               headers: {
                 "REMOTE_ADDR" => "10.1.1.1",
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present
        end

        post "/session/forgot_password.json",
             params: {
               login: user.email,
             },
             headers: {
               "REMOTE_ADDR" => "100.1.1.1",
             }

        # not allowed, max 6 a day
        expect(response.status).to eq(422)
      end
    end

    context "for a non existant username" do
      it "doesn't generate a new token for a made up username" do
        expect do
          post "/session/forgot_password.json", params: { login: "made_up" }
        end.not_to change(EmailToken, :count)
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
      end
    end

    context "for an existing username" do
      fab!(:user)

      context "when local login is disabled" do
        before do
          SiteSetting.enable_local_logins = false
          post "/session/forgot_password.json", params: { login: user.username }
        end

        it_behaves_like "failed to continue local login"
      end

      context "when SSO is enabled" do
        before do
          SiteSetting.discourse_connect_url = "https://www.example.com/sso"
          SiteSetting.discourse_connect_secret = "x" * 10
          SiteSetting.enable_discourse_connect = true

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }
        end

        it_behaves_like "failed to continue local login"
      end

      context "when local logins are disabled" do
        before do
          SiteSetting.enable_local_logins = false

          post "/session.json", params: { login: user.username, password: "myawesomepassword" }
        end

        it_behaves_like "failed to continue local login"
      end

      context "when local logins via email are disabled" do
        before { SiteSetting.enable_local_logins_via_email = false }

        it "does not matter, generates a new token for a made up username" do
          expect do
            post "/session/forgot_password.json", params: { login: user.username }
          end.to change(EmailToken, :count)
        end
      end

      it "generates a new token for a made up username" do
        expect do
          post "/session/forgot_password.json", params: { login: user.username }
        end.to change(EmailToken, :count)
      end

      it "enqueues an email" do
        post "/session/forgot_password.json", params: { login: user.username }
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
      end
    end

    context "when doing nothing to system username" do
      let(:system) { Discourse.system_user }

      it "generates no token for system username" do
        expect do
          post "/session/forgot_password.json", params: { login: system.username }
        end.not_to change(EmailToken, :count)
      end

      it "enqueues no email" do
        post "/session/forgot_password.json", params: { login: system.username }
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
      end
    end

    context "for a staged account" do
      let!(:staged) { Fabricate(:staged) }

      it "generates no token for staged username" do
        expect do
          post "/session/forgot_password.json", params: { login: staged.username }
        end.not_to change(EmailToken, :count)
      end

      it "enqueues no email" do
        post "/session/forgot_password.json", params: { login: staged.username }
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
      end
    end

    context "when in staff writes only mode" do
      before { Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY) }

      it "allows staff to forget their password" do
        post "/session/forgot_password.json", params: { login: admin.username }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
      end

      it "doesn't allow non-staff to forget their password" do
        post "/session/forgot_password.json", params: { login: user.username }
        expect(response.status).to eq(503)
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
      end
    end
  end

  describe "#redeem_password_reset_code" do
    before { SiteSetting.enable_local_logins_via_code = true }

    def request_password_reset_code
      post "/session/forgot_password.json", params: { login: user.email }
      Jobs::SendEmailLoginCode.jobs.last["args"].first["code"]
    end

    it "exchanges the code for a reset page and changes the password there" do
      code = request_password_reset_code

      post "/session/password-reset-code/verify.json", params: { login_code: code }

      expect(response.status).to eq(200)
      reset_url = response.parsed_body["redirect_url"]
      expect(reset_url).to start_with("/u/password-reset/")
      expect(user.user_auth_tokens).to be_empty

      get reset_url
      put reset_url, params: { password: "aNewSecurePassword123!" }

      expect(response.status).to eq(200)
      expect(user.reload.confirm_password?("aNewSecurePassword123!")).to eq(true)
    end

    it "keeps login and reset codes usable only for their own flow" do
      SecureRandom
        .stubs(:random_number)
        .with(10**EmailLoginCode::CODE_LENGTH)
        .returns(123_456, 654_321)
      reset_code = request_password_reset_code
      get "/session/hp.json"
      honeypot = response.parsed_body
      post "/session/login-code.json",
           params: {
             email: user.email,
             password_confirmation: honeypot["value"],
             challenge: honeypot["challenge"].reverse,
           }
      login_code = Jobs::SendEmailLoginCode.jobs.last["args"].first["code"]

      post "/session/password-reset-code/verify.json", params: { login_code: }
      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))

      post "/session/login-code/verify.json", params: { email: user.email, login_code: reset_code }
      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
      expect(user.user_auth_tokens).to be_empty

      post "/session/password-reset-code/verify.json", params: { login_code: reset_code }
      expect(response.parsed_body["redirect_url"]).to start_with("/u/password-reset/")

      post "/session/login-code/verify.json", params: { email: user.email, login_code: }
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("user", "username")).to eq(user.username)
      expect(user.user_auth_tokens.count).to eq(1)
    end

    it "requires the existing second factor before changing the password" do
      second_factor = Fabricate(:user_second_factor_totp, user:)
      code = request_password_reset_code
      post "/session/password-reset-code/verify.json", params: { login_code: code }
      reset_url = response.parsed_body["redirect_url"]

      get reset_url
      put reset_url, params: { password: "aNewSecurePassword123!" }

      expect(user.reload.confirm_password?("aNewSecurePassword123!")).to eq(false)
      expect(user.user_auth_tokens).to be_empty

      put reset_url,
          params: {
            password: "aNewSecurePassword123!",
            second_factor_token: ROTP::TOTP.new(second_factor.data).now,
            second_factor_method: UserSecondFactor.methods[:totp],
          }

      expect(response.status).to eq(200)
      expect(user.reload.confirm_password?("aNewSecurePassword123!")).to eq(true)
    end

    it "rejects a code from another browser even when its identifiers are supplied" do
      code = request_password_reset_code
      login_code = EmailLoginCode.for_email(user.email).sole
      reset!

      expect do
        post "/session/password-reset-code/verify.json",
             params: {
               login_code: code,
               login_code_id: login_code.id,
               user_id: user.id,
             }
      end.not_to change(EmailToken, :count)

      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
    end

    it "invalidates the previous code when another is requested" do
      SecureRandom
        .stubs(:random_number)
        .with(10**EmailLoginCode::CODE_LENGTH)
        .returns(123_456, 654_321)
      previous_code = request_password_reset_code
      code = request_password_reset_code

      post "/session/password-reset-code/verify.json", params: { login_code: previous_code }
      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))

      post "/session/password-reset-code/verify.json", params: { login_code: code }
      expect(response.parsed_body["redirect_url"]).to be_present
    end

    it "keeps the latest code usable when a resend is rate limited" do
      RateLimiter.enable
      request_password_reset_code
      request_password_reset_code
      code = request_password_reset_code

      post "/session/forgot_password.json", params: { login: user.email }
      expect(response.status).to eq(422)

      post "/session/password-reset-code/verify.json", params: { login_code: code }
      expect(response.status).to eq(200)
      expect(response.parsed_body["redirect_url"]).to be_present
    end

    it "allows the code to be redeemed only once" do
      code = request_password_reset_code
      post "/session/password-reset-code/verify.json", params: { login_code: code }

      expect do
        post "/session/password-reset-code/verify.json", params: { login_code: code }
      end.not_to change(EmailToken, :count)

      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
    end

    it "clears an earlier reset request when the next account is unknown" do
      code = request_password_reset_code
      post "/session/forgot_password.json", params: { login: "unknown@example.com" }
      post "/session/password-reset-code/verify.json", params: { login_code: code }

      expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
      expect(user.email_tokens.where(scope: EmailToken.scopes[:password_reset])).to be_empty
    end

    it "returns 404 when email codes are disabled" do
      SiteSetting.enable_local_logins_via_code = false
      post "/session/password-reset-code/verify.json", params: { login_code: "123456" }

      expect(response.status).to eq(404)
    end

    it "blocks verification when local logins are disabled" do
      code = request_password_reset_code
      SiteSetting.enable_local_logins = false
      post "/session/password-reset-code/verify.json", params: { login_code: code }

      expect(response.status).to eq(403)
      expect(user.email_tokens.where(scope: EmailToken.scopes[:password_reset])).to be_empty
    end

    it "blocks nonstaff when staff writes only mode is enabled after requesting a code" do
      code = request_password_reset_code
      Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY)
      post "/session/password-reset-code/verify.json", params: { login_code: code }

      expect(response.status).to eq(503)
      expect(user.email_tokens.where(scope: EmailToken.scopes[:password_reset])).to be_empty
    end

    it "rate limits verification attempts" do
      RateLimiter.enable

      6.times { post "/session/password-reset-code/verify.json", params: { login_code: "123456" } }
      post "/session/password-reset-code/verify.json", params: { login_code: "123456" }

      expect(response.status).to eq(429)
    end
  end

  describe "#current" do
    context "when not logged in" do
      it "returns 404" do
        get "/session/current.json"
        expect(response.status).to eq(404)
      end
    end

    context "when logged in" do
      fab!(:user)

      before { sign_in(user) }

      it "returns the JSON for the user" do
        get "/session/current.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        json = response.parsed_body
        expect(json["current_user"]).to be_present
        expect(json["current_user"]["id"]).to eq(user.id)
      end

      it "does not include a featured topic the user cannot see" do
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        featured_topic = Fabricate(:topic, category: private_category)
        user.user_profile.update!(featured_topic_id: featured_topic.id)

        get "/session/current.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["current_user"]).not_to have_key("featured_topic")
      end
    end

    context "when logged in as an anonymous shadow user" do
      fab!(:master_user) { Fabricate(:user, trust_level: TrustLevel[3]) }

      before do
        SiteSetting.allow_anonymous_mode = true
        SiteSetting.anonymous_posting_allowed_groups = Group::AUTO_GROUPS[:trust_level_1].to_s
      end

      it "stops authenticating when the master account is suspended", :aggregate_failures do
        sign_in_and_switch_to_anonymous_mode(master_user)

        get "/session/current.json"
        expect(response.status).to eq(200)

        UserSuspender.new(
          master_user,
          suspended_till: 1.day.from_now,
          reason: "spam",
          by_user: admin,
        ).suspend

        get "/session/current.json"

        expect(response.status).to eq(404)
        expect(response.body).to be_blank
      end

      it "stops authenticating when the master account is deactivated", :aggregate_failures do
        sign_in_and_switch_to_anonymous_mode(master_user)

        get "/session/current.json"
        expect(response.status).to eq(200)

        master_user.deactivate(admin)

        get "/session/current.json"

        expect(response.status).to eq(404)
        expect(response.body).to be_blank
      end
    end
  end

  describe "#second_factor_auth_show" do
    let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }

    it "can work for anon" do
      post "/session/2fa/test-action?username=#{user.username}", xhr: true
      expect(response.status).to eq(403)

      nonce = response.parsed_body["second_factor_challenge_nonce"]
      get "/session/2fa.json", params: { nonce: nonce }
      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).not_to be_present
    end

    it "throws an error if logged in to a different user" do
      sign_in user
      other_user = Fabricate(:user)
      post "/session/2fa/test-action?username=#{other_user.username}", xhr: true

      expect(response.status).to eq(400)
      expect(response.parsed_body["result"]).to eq("wrong user")
    end

    context "when logged in" do
      before { sign_in(user) }

      it "returns 404 if there is no challenge for the given nonce" do
        get "/session/2fa.json", params: { nonce: "asdasdsadsad" }
        expect(response.status).to eq(404)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("second_factor_auth.challenge_not_found"),
        )
      end

      it "returns 404 if the nonce does not match the challenge nonce" do
        post "/session/2fa/test-action"
        get "/session/2fa.json", params: { nonce: "wrongnonce" }
        expect(response.status).to eq(404)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("second_factor_auth.challenge_not_found"),
        )
      end

      it "returns 401 if the challenge nonce has expired" do
        post "/session/2fa/test-action", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        get "/session/2fa.json", params: { nonce: nonce }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present

        freeze_time (SecondFactor::AuthManager::MAX_CHALLENGE_AGE + 1.minute).from_now
        get "/session/2fa.json", params: { nonce: nonce }
        expect(response.status).to eq(401)
        expect(response.parsed_body["error"]).to eq(I18n.t("second_factor_auth.challenge_expired"))
      end

      it "responds with challenge data" do
        post "/session/2fa/test-action", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        get "/session/2fa.json", params: { nonce: nonce }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        challenge_data = response.parsed_body
        expect(challenge_data["totp_enabled"]).to eq(true)
        expect(challenge_data["backup_enabled"]).to eq(false)
        expect(challenge_data["security_keys_enabled"]).to eq(false)
        expect(challenge_data["passkeys_enabled"]).to eq(false)
        expect(challenge_data["allowed_methods"]).to contain_exactly(
          UserSecondFactor.methods[:totp],
          UserSecondFactor.methods[:security_key],
          UserSecondFactor.methods[:passkey],
        )
        expect(challenge_data["description"]).to eq("this is description for test action")

        Fabricate(
          :user_security_key_with_random_credential,
          user: user,
          name: "Enabled YubiKey",
          enabled: true,
        )
        Fabricate(:user_second_factor_backup, user: user)
        post "/session/2fa/test-action", params: { allow_backup_codes: true }, xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        get "/session/2fa.json", params: { nonce: nonce }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        challenge_data = response.parsed_body
        expect(challenge_data["totp_enabled"]).to eq(true)
        expect(challenge_data["backup_enabled"]).to eq(true)
        expect(challenge_data["security_keys_enabled"]).to eq(true)
        expect(challenge_data["allowed_credential_ids"]).to be_present
        expect(challenge_data["challenge"]).to be_present
        expect(challenge_data["allowed_methods"]).to contain_exactly(
          UserSecondFactor.methods[:totp],
          UserSecondFactor.methods[:security_key],
          UserSecondFactor.methods[:passkey],
          UserSecondFactor.methods[:backup_codes],
        )
      end

      context "when the user has a passkey and allow_passkeys_for_2fa is enabled" do
        before { SiteSetting.allow_passkeys_for_2fa = true }

        let!(:passkey) do
          Fabricate(
            :user_security_key,
            user: user,
            credential_id: valid_passkey_data[:credential_id],
            public_key: valid_passkey_data[:public_key],
            factor_type: UserSecurityKey.factor_types[:first_factor],
          )
        end

        it "exposes the passkey credentials separately from security keys" do
          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]
          get "/session/2fa.json", params: { nonce: nonce }

          expect(response.status).to eq(200)
          challenge_data = response.parsed_body
          expect(challenge_data["passkeys_enabled"]).to eq(true)
          expect(challenge_data["security_keys_enabled"]).to eq(false)
          expect(challenge_data["allowed_credential_ids"]).to be_blank
          expect(challenge_data["passkey_allowed_credential_ids"]).to contain_exactly(
            valid_passkey_data[:credential_id],
          )
          expect(challenge_data["challenge"]).to be_present
        end

        it "keeps the allow-lists disjoint when the user also has a security key" do
          Fabricate(:user_security_key_with_random_credential, user: user, name: "YubiKey")

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]
          get "/session/2fa.json", params: { nonce: nonce }

          expect(response.status).to eq(200)
          challenge_data = response.parsed_body
          expect(challenge_data["passkeys_enabled"]).to eq(true)
          expect(challenge_data["security_keys_enabled"]).to eq(true)
          expect(challenge_data["passkey_allowed_credential_ids"]).to contain_exactly(
            valid_passkey_data[:credential_id],
          )
          expect(challenge_data["allowed_credential_ids"]).to be_present
          expect(challenge_data["allowed_credential_ids"]).not_to include(
            valid_passkey_data[:credential_id],
          )
        end
      end

      context "when the user has a passkey and allow_passkeys_for_2fa is disabled" do
        before { SiteSetting.allow_passkeys_for_2fa = false }

        let!(:passkey) { Fabricate(:passkey_with_random_credential, user: user) }

        it "does not expose the passkey" do
          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]
          get "/session/2fa.json", params: { nonce: nonce }

          expect(response.status).to eq(200)
          challenge_data = response.parsed_body
          expect(challenge_data["passkeys_enabled"]).to eq(false)
          expect(challenge_data["allowed_credential_ids"]).to be_blank
          expect(challenge_data["passkey_allowed_credential_ids"]).to be_blank
        end
      end
    end
  end

  describe "#second_factor_auth_perform" do
    let!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user) }

    it "works as anon" do
      post "/session/2fa/test-action?username=#{user.username}", xhr: true
      nonce = response.parsed_body["second_factor_challenge_nonce"]

      token = ROTP::TOTP.new(user_second_factor.data).now
      post "/session/2fa.json",
           params: {
             nonce: nonce,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: token,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).not_to be_present

      post "/session/2fa/test-action?username=#{user.username}",
           params: {
             second_factor_nonce: nonce,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).not_to be_present
      expect(response.parsed_body["result"]).to eq("second_factor_auth_completed")
    end

    it "prevents use by different user" do
      other_user = Fabricate(:user)

      post "/session/2fa/test-action?username=#{user.username}", xhr: true
      expect(response.status).to eq(403)
    end

    context "when signed in" do
      before { sign_in(user) }

      it "returns 401 if the challenge nonce has expired" do
        post "/session/2fa/test-action", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]

        freeze_time (SecondFactor::AuthManager::MAX_CHALLENGE_AGE + 1.minute).from_now
        token = ROTP::TOTP.new(user_second_factor.data).now
        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_method: UserSecondFactor.methods[:totp],
               second_factor_token: token,
             }
        expect(response.status).to eq(401)
        expect(response.parsed_body["error"]).to eq(I18n.t("second_factor_auth.challenge_expired"))
      end

      it "returns 403 if the 2FA method is not allowed" do
        Fabricate(:user_second_factor_backup, user: user)
        post "/session/2fa/test-action", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_method: UserSecondFactor.methods[:backup_codes],
               second_factor_token: "iAmValidBackupCode",
             }
        expect(response.status).to eq(403)
      end

      it "returns 403 if the user disables the 2FA method in the middle of the 2FA process" do
        post "/session/2fa/test-action", xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]
        token = ROTP::TOTP.new(user_second_factor.data).now
        user_second_factor.destroy!
        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_method: UserSecondFactor.methods[:totp],
               second_factor_token: token,
             }
        expect(response.status).to eq(403)
      end

      it "requires proof of a factor, not just an OK result for an unenrolled account" do
        post "/session/2fa/test-action", xhr: true
        nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
        # A factor can disappear between the eligibility check and authentication.
        User
          .any_instance
          .stubs(:authenticate_second_factor)
          .returns(SecondFactorManager::SecondFactorAuthenticationResult.new(true))

        post "/session/2fa.json",
             params: {
               nonce:,
               second_factor_method: UserSecondFactor.methods[:totp],
             }
        expect(response).to have_http_status(:forbidden)
        post "/session/2fa/test-action", params: { second_factor_nonce: nonce }, xhr: true
        expect(response).to have_http_status(:unauthorized)
      end

      it "marks the challenge as successful if the 2fa succeeds" do
        post "/session/2fa/test-action", params: { redirect_url: "/ggg" }, xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]

        token = ROTP::TOTP.new(user_second_factor.data).now
        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_method: UserSecondFactor.methods[:totp],
               second_factor_token: token,
             }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        expect(response.parsed_body["ok"]).to eq(true)
        expect(response.parsed_body["callback_method"]).to eq("POST")
        expect(response.parsed_body["callback_path"]).to eq("/session/2fa/test-action")
        expect(response.parsed_body["redirect_url"]).to eq("/ggg")

        post "/session/2fa/test-action", params: { second_factor_nonce: nonce }
        expect(response.status).to eq(200)
        expect(response.parsed_body["error"]).not_to be_present
        expect(response.parsed_body["result"]).to eq("second_factor_auth_completed")
      end

      it "preserves the replacement challenge when an earlier verification finishes late" do
        post "/session/2fa/test-action", xhr: true
        original_nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
        replacement_nonce = nil
        result = SecondFactorManager::SecondFactorAuthenticationResult.new(true)
        result.used_2fa_method = UserSecondFactor.methods[:totp]
        User
          .any_instance
          .stubs(:authenticate_second_factor)
          .with do |_params, session|
            guardian = user.guardian
            action = TestSecondFactorAction.new(guardian, request, target_user: user)
            manager = SecondFactor::AuthManager.new(guardian, action, target_user: user)
            begin
              manager.run!(request, { redirect_url: "/replacement" }, session)
            rescue SecondFactor::AuthManager::SecondFactorRequired => error
              replacement_nonce = error.nonce
            end
            true
          end
          .returns(result)

        post "/session/2fa.json",
             params: {
               nonce: original_nonce,
               second_factor_method: UserSecondFactor.methods[:totp],
               second_factor_token: "unused",
             }
        expect(response.status).to eq(404)

        expect(replacement_nonce).to be_present
        get "/session/2fa.json", params: { nonce: replacement_nonce }
        expect(response.status).to eq(200)

        post "/session/2fa/test-action", params: { second_factor_nonce: original_nonce }
        expect(response.status).to eq(404)
        post "/session/2fa/test-action", params: { second_factor_nonce: replacement_nonce }
        expect(response.status).to eq(401)
      end

      it "does not mark the challenge as successful if the 2fa fails" do
        post "/session/2fa/test-action", params: { redirect_url: "/ggg" }, xhr: true
        nonce = response.parsed_body["second_factor_challenge_nonce"]

        token = ROTP::TOTP.new(user_second_factor.data).now.to_i
        token += token == 999_999 ? -1 : 1
        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_method: UserSecondFactor.methods[:totp],
               second_factor_token: token.to_s,
             }
        expect(response.status).to eq(400)
        expect(response.parsed_body["ok"]).to eq(false)
        expect(response.parsed_body["reason"]).to eq("invalid_second_factor")
        expect(response.parsed_body["error"]).to eq(I18n.t("login.invalid_second_factor_code"))

        post "/session/2fa/test-action", params: { second_factor_nonce: nonce }
        expect(response.status).to eq(401)
      end

      context "with a passkey credential" do
        let!(:passkey) do
          Fabricate(
            :user_security_key,
            user: user,
            credential_id: valid_passkey_data[:credential_id],
            public_key: valid_passkey_data[:public_key],
            factor_type: UserSecurityKey.factor_types[:first_factor],
          )
        end

        before do
          user.create_or_fetch_secure_identifier
          DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
        end

        it "satisfies 2fa when allow_passkeys_for_2fa is enabled" do
          SiteSetting.allow_passkeys_for_2fa = true
          simulate_localhost_passkey_challenge

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]

          post "/session/2fa.json",
               params: {
                 nonce: nonce,
                 second_factor_method: UserSecondFactor.methods[:passkey],
                 second_factor_token: valid_passkey_auth_data,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["ok"]).to eq(true)
        end

        it "is rejected when allow_passkeys_for_2fa is disabled" do
          SiteSetting.allow_passkeys_for_2fa = false
          simulate_localhost_passkey_challenge

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]

          post "/session/2fa.json",
               params: {
                 nonce: nonce,
                 second_factor_method: UserSecondFactor.methods[:passkey],
                 second_factor_token: valid_passkey_auth_data,
               }

          expect(response.status).to eq(403)
        end

        it "rejects a passkey assertion posted as the security key ceremony" do
          SiteSetting.allow_passkeys_for_2fa = true
          simulate_localhost_passkey_challenge
          Fabricate(:user_security_key_with_random_credential, user: user, name: "YubiKey")

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]

          post "/session/2fa.json",
               params: {
                 nonce: nonce,
                 second_factor_method: UserSecondFactor.methods[:security_key],
                 second_factor_token: valid_passkey_auth_data,
               }

          expect(response.status).to eq(400)
          expect(response.parsed_body["error"]).to eq(I18n.t("webauthn.validation.ownership_error"))
        end

        it "rejects a security key assertion posted as the passkey ceremony" do
          SiteSetting.allow_passkeys_for_2fa = true
          simulate_localhost_passkey_challenge
          Fabricate(
            :user_security_key,
            user: user,
            public_key: valid_security_key_data[:public_key],
            credential_id: valid_security_key_data[:credential_id],
          )

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]

          post "/session/2fa.json",
               params: {
                 nonce: nonce,
                 second_factor_method: UserSecondFactor.methods[:passkey],
                 second_factor_token: valid_security_key_auth_post_data,
               }

          expect(response.status).to eq(400)
          expect(response.parsed_body["error"]).to eq(I18n.t("webauthn.validation.ownership_error"))
        end

        it "rejects an assertion from a disabled passkey even when the user has another enabled passkey" do
          SiteSetting.allow_passkeys_for_2fa = true
          simulate_localhost_passkey_challenge
          passkey.update!(enabled: false)
          Fabricate(:passkey_with_random_credential, user: user)

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]

          post "/session/2fa.json",
               params: {
                 nonce: nonce,
                 second_factor_method: UserSecondFactor.methods[:passkey],
                 second_factor_token: valid_passkey_auth_data,
               }

          expect(response.status).to eq(400)
          expect(response.parsed_body["error"]).to eq(I18n.t("webauthn.validation.not_found_error"))
        end

        it "satisfies 2fa for a passkey-only user when the passkey method is submitted" do
          user_second_factor.destroy!
          SiteSetting.allow_passkeys_for_2fa = true
          simulate_localhost_passkey_challenge

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]

          post "/session/2fa.json",
               params: {
                 nonce: nonce,
                 second_factor_method: UserSecondFactor.methods[:passkey],
                 second_factor_token: valid_passkey_auth_data,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["ok"]).to eq(true)
        end

        it "rejects non-passkey methods for a passkey-only user" do
          user_second_factor.destroy!
          SiteSetting.allow_passkeys_for_2fa = true

          post "/session/2fa/test-action", xhr: true
          nonce = response.parsed_body["second_factor_challenge_nonce"]

          [
            UserSecondFactor.methods[:security_key],
            UserSecondFactor.methods[:totp],
          ].each do |method|
            post "/session/2fa.json", params: { nonce: nonce, second_factor_method: method }
            expect(response.status).to eq(403)
          end
        end
      end
    end
  end

  describe "#passkey_challenge" do
    it "returns a challenge for an anonymous user" do
      get "/session/passkey/challenge.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["challenge"]).not_to eq(nil)
    end

    it "returns a challenge for an authenticated user" do
      sign_in(user)
      get "/session/passkey/challenge.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["challenge"]).not_to eq(nil)
    end

    it "reset challenge on subsequent calls" do
      get "/session/passkey/challenge.json"
      expect(response.status).to eq(200)
      challenge1 = response.parsed_body["challenge"]

      get "/session/passkey/challenge.json"
      expect(response.parsed_body["challenge"]).not_to eq(challenge1)
    end

    it "fails if local logins are not allowed" do
      SiteSetting.enable_local_logins = false

      get "/session/passkey/challenge.json"
      expect(response.status).to eq(403)
    end
  end

  describe "#passkey_login" do
    before { DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000") }

    it "returns 404 if feature is not enabled" do
      SiteSetting.enable_passkeys = false

      post "/session/passkey/auth.json"
      expect(response.status).to eq(404)
    end

    context "when enable_passkeys is enabled" do
      before { SiteSetting.enable_passkeys = true }

      it "fails if public key param is missing" do
        post "/session/passkey/auth.json"
        expect(response.status).to eq(400)

        json = response.parsed_body
        expect(json["errors"][0]).to include("param is missing")
        expect(json["errors"][0]).to include("publicKeyCredential")
      end

      it "fails on malformed credentials" do
        post "/session/passkey/auth.json", params: { publicKeyCredential: "someboringstring" }
        expect(response.status).to eq(401)

        json = response.parsed_body
        expect(json["errors"][0]).to eq(
          I18n.t("webauthn.validation.malformed_public_key_credential_error"),
        )
      end

      it "fails on invalid credentials" do
        post "/session/passkey/auth.json",
             params: {
               # creds are well-formed but security key is not registered
               publicKeyCredential: {
                 signature:
                   "MEYCIQDYtbfkTGHOfizXHBHltn5KOq1eC3EM6Uq4peZ0L+3wMwIhAMgzm88qOOZ7SPYh5M6zvKMjVsUAne7n9RKdN/4Bb6z8",
                 clientData:
                   "eyJ0eXBlIjoid2ViYXV0aG4uZ2V0IiwiY2hhbGxlbmdlIjoiWmpJMk16UmxNMlV3TkRSaFl6QmhNemczTURjMlpUaGhaR1l5T1dGaU5qSXpNamMxWmpCaU9EVmxNVFUzTURaaVpEaGpNVEUwTVdJeU1qRXkiLCJvcmlnaW4iOiJodHRwOi8vbG9jYWxob3N0OjMwMDAiLCJjcm9zc09yaWdpbiI6ZmFsc2x9",
                 authenticatorData: "SZYN5YgOjGh0NBcPZHZgW4/krrmihjLHmVzzuoMdl2MFAAAAAA==",
                 credentialId: "humAArAAAiZZuwFE/F9Gi4BAVTsRL/FowuzQsYTPKIk=",
               },
             }

        expect(response.status).to eq(401)
        json = response.parsed_body
        expect(json["errors"][0]).to eq(I18n.t("webauthn.validation.not_found_error"))
      end

      context "when user has a valid registered passkey" do
        let!(:passkey) do
          Fabricate(
            :user_security_key,
            credential_id: valid_passkey_data[:credential_id],
            public_key: valid_passkey_data[:public_key],
            user: user,
            factor_type: UserSecurityKey.factor_types[:first_factor],
            last_used: nil,
            name: "A key",
          )
        end

        it "fails if local logins are not allowed" do
          SiteSetting.enable_local_logins = false

          post "/session/passkey/auth.json",
               params: {
                 publicKeyCredential: valid_passkey_auth_data,
               }
          expect(response.status).to eq(403)
        end

        it "fails when the key is registered to another user" do
          simulate_localhost_passkey_challenge
          user.activate
          user.create_or_fetch_secure_identifier
          post "/session/passkey/auth.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(SecureRandom.hex(20)) },
                   ),
               }
          expect(response.status).to eq(401)
          json = response.parsed_body
          expect(json["errors"][0]).to eq(I18n.t("webauthn.validation.ownership_error"))
          expect(session[:current_user_id]).to eq(nil)
        end

        it "fails when discourse connect is enabled" do
          SiteSetting.discourse_connect_url = "https://www.example.com/sso"
          SiteSetting.discourse_connect_secret = "x" * 10
          SiteSetting.enable_discourse_connect = true
          simulate_localhost_passkey_challenge
          user.activate
          user.create_or_fetch_secure_identifier
          post "/session/passkey/auth.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(user.secure_identifier) },
                   ),
               }
          expect(response.status).to eq(403)
        end

        it "logs the user in and grants fresh login trust" do
          simulate_localhost_passkey_challenge
          user.activate
          user.create_or_fetch_secure_identifier
          post "/session/passkey/auth.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(user.secure_identifier) },
                   ),
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).not_to be_present

          expect(session[:current_user_id]).to eq(user.id)

          get "/u/trusted-session.json"
          expect(response.parsed_body["success"]).to eq("OK")
        end

        it "does not log in a suspended user" do
          simulate_localhost_passkey_challenge
          user.activate
          user.create_or_fetch_secure_identifier
          user.update!(suspended_till: 2.days.from_now, suspended_at: Time.zone.now)

          post "/session/passkey/auth.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(user.secure_identifier) },
                   ),
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to be_present
          expect(response.parsed_body["reason"]).to eq("suspended")
          expect(session[:current_user_id]).to be_nil
        end

        it "does not log in a user from a screened IP address" do
          simulate_localhost_passkey_challenge
          user.activate
          user.create_or_fetch_secure_identifier
          ScreenedIpAddress.all.destroy_all
          get "/"
          Fabricate(:screened_ip_address, ip_address: request.remote_ip)

          post "/session/passkey/auth.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(user.secure_identifier) },
                   ),
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to be_present
          expect(session[:current_user_id]).to be_nil
        end

        it "does not log in an unapproved user when must_approve_users is enabled" do
          SiteSetting.must_approve_users = true
          simulate_localhost_passkey_challenge
          user.activate
          user.create_or_fetch_secure_identifier
          user.update_columns(approved: false)

          post "/session/passkey/auth.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(user.secure_identifier) },
                   ),
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(I18n.t("login.not_approved"))
          expect(session[:current_user_id]).to be_nil
        end

        context "with a valid discourse connect provider" do
          before do
            sso = DiscourseConnectBase.new
            sso.nonce = "mynonce"
            sso.sso_secret = "topsecret"
            sso.return_sso_url = "http://somewhere.over.rainbow/sso"
            cookies[:sso_payload] = sso.payload

            provider_uid = 12_345
            UserAssociatedAccount.create!(
              provider_name: "google_oauth2",
              provider_uid: provider_uid,
              user: user,
            )

            SiteSetting.enable_discourse_connect_provider = true
            SiteSetting.discourse_connect_secret = sso.sso_secret
            SiteSetting.discourse_connect_provider_secrets =
              "somewhere.over.rainbow|#{sso.sso_secret}"
          end

          it "logs the user in" do
            simulate_localhost_passkey_challenge
            user.activate
            user.create_or_fetch_secure_identifier
            post "/session/passkey/auth.json",
                 params: {
                   publicKeyCredential:
                     valid_passkey_auth_data.merge(
                       { userHandle: Base64.strict_encode64(user.secure_identifier) },
                     ),
                 }
            expect(response.status).to eq(302)
            expect(response.location).to start_with("http://somewhere.over.rainbow/sso")
          end
        end
      end
    end
  end

  describe "#scopes" do
    context "when not a valid api request" do
      it "returns 404" do
        get "/session/scopes.json"
        expect(response.status).to eq(404)
      end
    end

    context "when a valid api request" do
      let(:admin) { Fabricate(:admin) }
      let(:scope) do
        ApiKeyScope.new(resource: "topics", action: "read", allowed_parameters: { topic_id: "3" })
      end
      let(:api_key) { Fabricate(:api_key, user: admin, api_key_scopes: [scope]) }

      it "returns the scopes of the api key" do
        get "/session/scopes.json",
            headers: {
              "Api-Key": api_key.key,
              "Api-Username": admin.username,
            }
        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["scopes"].size).to eq(1)
        expect(json["scopes"].first["resource"]).to eq("topics")
        expect(json["scopes"].first["action"]).to eq("read")
        expect(json["scopes"].first["allowed_parameters"]).to eq({ topic_id: "3" }.as_json)
      end
    end
  end
end
