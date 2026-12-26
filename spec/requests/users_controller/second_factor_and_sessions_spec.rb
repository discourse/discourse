# frozen_string_literal: true

require "rotp"
require "discourse_ip_info"

RSpec.describe UsersController do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user1) do
    Fabricate(:user, username: "someusername", refresh_auto_groups: true, created_at: 6.minutes.ago)
  end
  fab!(:another_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:invitee, :user)
  fab!(:inviter, :user)

  fab!(:admin)
  fab!(:moderator)
  fab!(:inactive_user)

  # Unfortunately, there are tests that depend on the user being created too
  # late for fab! to work.
  let(:user_deferred) { Fabricate(:user, refresh_auto_groups: true) }

  before { SiteSetting.hide_email_address_taken = false }

  describe "#remove_password" do
    it "requires login" do
      put "/u/#{user.username}/remove-password.json"
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    context "when logged in with no associated account, no passkeys" do
      before { sign_in(user) }

      it "fails without a server session" do
        put "/u/#{user.username}/remove-password.json" #
        expect(response.status).to eq(403)
      end

      it "fails with a server session" do
        stub_server_session_confirmed
        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(403)
      end
    end

    context "when logged in and has a passkey" do
      before do
        SiteSetting.enable_passkeys = true
        Fabricate(:passkey_with_random_credential, user: user)
        sign_in(user)
      end

      it "fails without a server session" do
        user.update!(created_at: 8.minutes.ago)
        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(403)
      end

      it "succeeds with a server session" do
        user.user_password.update_columns(created_at: 1.hour.ago)
        stub_server_session_confirmed
        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(200)
      end

      it "succeeds with a fresh login session and expires after the fresh login window" do
        freeze_time
        user.update!(created_at: 8.minutes.ago, password: "a_long_valid_password")
        user.user_password.update_columns(created_at: 1.hour.ago)
        EmailToken.confirm(Fabricate(:email_token, user:).token)

        post "/session.json", params: { login: user.username, password: "a_long_valid_password" }
        expect(response.status).to eq(200)

        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(200)

        user.update!(password: "another_valid_password")
        user.user_password.update_columns(created_at: 1.hour.ago)
        freeze_time 6.minutes.from_now

        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(403)
      end

      it "waits until login tokens issued before a password was added expire" do
        freeze_time
        user.user_password.update_columns(created_at: 2.minutes.ago)
        stub_server_session_confirmed

        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"].first).to eq(
          I18n.t("remove_password_too_soon", count: 10),
        )
        expect(user.reload.user_password).to be_present

        freeze_time 9.minutes.from_now
        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(200)
        expect(user.reload.user_password).to be_nil
      end
    end

    context "when logged in and has associated account" do
      let(:plugin_auth_provider) do
        authenticator_class =
          Class.new(Auth::ManagedAuthenticator) do
            def name
              "pluginauth"
            end

            def enabled?
              true
            end
          end

        provider = Auth::AuthProvider.new
        provider.authenticator = authenticator_class.new
        provider
      end

      before do
        DiscoursePluginRegistry.register_auth_provider(plugin_auth_provider)
        user.user_associated_accounts.create!(provider_name: "pluginauth", provider_uid: "foo")
        sign_in(user)
      end

      it "fails without a server session" do
        user.update!(created_at: 8.minutes.ago)
        put "/u/#{user.username}/remove-password.json" #
        expect(response.status).to eq(403)
      end

      it "succeeds with a server session" do
        user.user_password.update_columns(created_at: 1.hour.ago)
        stub_server_session_confirmed
        put "/u/#{user.username}/remove-password.json"
        expect(response.status).to eq(200)
      end

      after { DiscoursePluginRegistry.reset! }
    end
  end

  describe "#email_login" do
    before { SiteSetting.enable_local_logins_via_email = true }

    it "issues the login token for the current address when activation email changes before the lock" do
      user1.update!(active: false)
      changed_email = false
      allow_any_instance_of(User).to receive(:lock!).and_wrap_original do |lock, *args|
        if !changed_email
          changed_email = true
          user1.primary_email.update!(email: "new-address@example.com")
        end
        lock.call(*args)
      end

      post "/u/email-login.json", params: { login: user1.username }

      expect(response.status).to eq(200)
      expect(user1.email_tokens.where(scope: EmailToken.scopes[:email_login]).last.email).to eq(
        "new-address@example.com",
      )
    end

    it "applies the same per-login limits to known and unknown emails across IP addresses" do
      RateLimiter.enable
      SiteSetting.hide_email_address_taken = true
      freeze_time

      7.times do |attempt|
        responses =
          [user1.email, "unknown@example.com"].map do |login|
            post "/u/email-login.json",
                 params: {
                   login: attempt.odd? ? login.upcase : login,
                 },
                 headers: {
                   "REMOTE_ADDR" => "10.0.0.#{attempt + 1}",
                 }
            [response.status, response.parsed_body]
          end

        expect(responses.first).to eq(responses.last)
        expect(response.status).to eq([3, 6].include?(attempt) ? 422 : 200)
        freeze_time 61.seconds.from_now if attempt == 3
      end
    end

    it "silently limits account delivery across different logins when account existence is hidden" do
      RateLimiter.enable
      SiteSetting.hide_email_address_taken = true
      secondary_email = Fabricate(:secondary_email, user: user1).email
      freeze_time

      [["min", 3, 1.minute], ["hour", 6, 1.hour]].each do |period, max, duration|
        freeze_time 61.minutes.from_now
        limit = RateLimiter.new(nil, "email-login-#{period}-#{user1.id}", max, duration)
        max.times { limit.performed! }

        post "/u/email-login.json", params: { login: secondary_email }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq("success" => "OK", "hide_taken" => true)
        expect(Jobs::CriticalUserEmail.jobs).to be_empty
      end
    end

    it "delivers login mail during Redis read-only failover" do
      RateLimiter.enable
      SiteSetting.hide_email_address_taken = true
      allow(RateLimiter::PERFORM_LUA).to receive(:eval).and_raise(Redis::ReadOnlyError)

      expect_enqueued_with(job: :critical_user_email, args: { type: "email_login" }) do
        post "/u/email-login.json", params: { login: user1.email }
      end
      expect(response.status).to eq(200)
    end

    it "returns an account-limit error when account existence is visible" do
      RateLimiter.enable
      SiteSetting.hide_email_address_taken = false
      secondary_email = Fabricate(:secondary_email, user: user1).email
      freeze_time

      limit = RateLimiter.new(nil, "email-login-min-#{user1.id}", 3, 1.minute)
      limit.max.times { limit.performed! }

      post "/u/email-login.json", params: { login: secondary_email }
      expect(response.status).to eq(422)
      expect(Jobs::CriticalUserEmail.jobs).to be_empty
    end

    it "enqueues the right email" do
      post "/u/email-login.json", params: { login: user1.email }

      expect(response.status).to eq(200)
      expect(response.parsed_body["user_found"]).to eq(true)

      job_args = Jobs::CriticalUserEmail.jobs.last["args"].first
      expect(job_args["user_id"]).to eq(user1.id)
      expect(job_args["type"]).to eq("email_login")
      expect(EmailToken.hash_token(job_args["email_token"])).to eq(
        user1.email_tokens.last.token_hash,
      )
    end

    describe "when staff writes only mode is enabled" do
      before { Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY) }

      it "enqueues the right email for moderator" do
        user1.update!(moderator: true)

        expect { post "/u/email-login.json", params: { login: user1.email } }.to change {
          Jobs::CriticalUserEmail.jobs.count
        }.by(1)

        expect(response.status).to eq(200)
        expect(response.parsed_body["user_found"]).to eq(true)
      end

      it "enqueues the right email for admin" do
        user1.update!(admin: true)

        expect { post "/u/email-login.json", params: { login: user1.email } }.to change {
          Jobs::CriticalUserEmail.jobs.count
        }.by(1)

        expect(response.status).to eq(200)
        expect(response.parsed_body["user_found"]).to eq(true)
      end

      it "does not enqueue the email for a regular user" do
        expect { post "/u/email-login.json", params: { login: user1.email } }.not_to change {
          Jobs::CriticalUserEmail.jobs.count
        }

        expect(response.status).to eq(503)
      end
    end

    describe "when enable_local_logins_via_email is disabled" do
      before { SiteSetting.enable_local_logins_via_email = false }

      it "returns the disabled-login error" do
        post "/u/email-login.json", params: { login: user1.email }
        expect(response.status).to eq(404)
      end
    end

    describe "when username or email is not valid" do
      it "does not enqueue the login email" do
        post "/u/email-login.json", params: { login: "@random" }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["user_found"]).to eq(false)
        expect(json["hide_taken"]).to eq(false)
        expect(Jobs::CriticalUserEmail.jobs).to eq([])
      end
    end

    describe "when hide_email_address_taken is true" do
      it "returns a generic response" do
        SiteSetting.hide_email_address_taken = true
        post "/u/email-login.json", params: { login: user1.email }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json.has_key?("user_found")).to eq(false)
        expect(json["hide_taken"]).to eq(true)
      end
    end

    describe "when user is already logged in" do
      it "redirects to the root path" do
        sign_in(user1)
        post "/u/email-login.json", params: { login: user1.email }

        expect(response).to redirect_to("/")
      end
    end
  end

  describe "#create_second_factor_totp" do
    context "when not logged in" do
      it "requires authentication" do
        post "/users/second_factors.json", params: { password: "wrongpassword" }

        expect(response.status).to eq(403)
      end
    end

    context "when logged in" do
      before { sign_in(user1) }

      describe "create 2fa request" do
        it "fails when the session is unconfirmed" do
          post "/users/create_second_factor_totp.json"

          expect(response.status).to eq(403)
        end

        describe "when local logins are disabled" do
          it "rejects TOTP creation when local logins are disabled" do
            SiteSetting.enable_local_logins = false

            post "/users/create_second_factor_totp.json"

            expect(response.status).to eq(403)
            expect(response.parsed_body["error_type"]).to eq(
              "second_factor_external_login_required",
            )
          end
        end

        describe "when SSO is enabled" do
          it "rejects TOTP creation when SSO is enabled" do
            SiteSetting.discourse_connect_url = "http://someurl.com"
            SiteSetting.discourse_connect_secret = "x" * 10
            SiteSetting.enable_discourse_connect = true

            post "/users/create_second_factor_totp.json"

            expect(response.status).to eq(404)
          end
        end

        it "succeeds on a confirmed session" do
          stub_server_session_confirmed
          post "/users/create_second_factor_totp.json"

          expect(response.status).to eq(200)

          response_body = response.parsed_body

          expect(response_body["key"]).to be_present
          expect(response_body["qr"]).to be_present
        end

        it "raises an error without a confirmed or fresh session" do
          post "/users/create_second_factor_totp.json"

          expect(response.status).to eq(403)
        end

        it "allows creating 2FA during a fresh login session and rejects after it expires" do
          freeze_time
          user1.update!(password: "a_long_valid_password")
          EmailToken.confirm(Fabricate(:email_token, user: user1).token)

          post "/session.json", params: { login: user1.username, password: "a_long_valid_password" }
          expect(response.status).to eq(200)

          post "/users/create_second_factor_totp.json"
          expect(response.status).to eq(200)

          freeze_time 6.minutes.from_now
          post "/users/create_second_factor_totp.json"
          expect(response.status).to eq(403)
        end
      end
    end
  end

  describe "#enable_second_factor_totp" do
    before { sign_in(user1) }

    def create_totp
      stub_server_session_confirmed
      post "/users/create_second_factor_totp.json"
    end

    it "creates a totp for the user successfully" do
      create_totp
      token = ROTP::TOTP.new(server_session["staged-totp-#{user1.id}"]).now

      post "/users/enable_second_factor_totp.json",
           params: {
             name: "test",
             second_factor_token: token,
           }

      expect(response.status).to eq(200)
      expect(user1.user_second_factors.count).to eq(1)
    end

    it "rate limits by IP address" do
      RateLimiter.enable

      create_totp
      token = ROTP::TOTP.new(server_session["staged-totp-#{user1.id}"]).now

      7.times do |x|
        post "/users/enable_second_factor_totp.json",
             params: {
               name: "test",
               second_factor_token: token,
             }
      end

      expect(response.status).to eq(429)
    end

    it "rate limits by username" do
      RateLimiter.enable

      create_totp
      token = ROTP::TOTP.new(server_session["staged-totp-#{user1.id}"]).now

      7.times do |x|
        post "/users/enable_second_factor_totp.json",
             params: {
               name: "test",
               second_factor_token: token,
             },
             env: {
               REMOTE_ADDR: "1.2.3.#{x}",
             }
      end

      expect(response.status).to eq(429)
    end

    context "when an incorrect token is provided" do
      before do
        create_totp
        post "/users/enable_second_factor_totp.json",
             params: {
               name: "test",
               second_factor_token: "123456",
             }
      end

      it "shows a helpful error message to the user" do
        expect(response.parsed_body["error"]).to eq(I18n.t("login.invalid_second_factor_code"))
      end
    end

    context "when a name is not provided" do
      before do
        create_totp
        post "/users/enable_second_factor_totp.json", params: { second_factor_token: "123456" }
      end

      it "shows a helpful error message to the user" do
        expect(response.parsed_body["error"]).to eq(I18n.t("login.missing_second_factor_name"))
      end
    end

    context "when a token is not provided" do
      before do
        create_totp
        post "/users/enable_second_factor_totp.json", params: { name: "test" }
      end

      it "shows a helpful error message to the user" do
        expect(response.parsed_body["error"]).to eq(I18n.t("login.missing_second_factor_code"))
      end
    end

    it "doesn't allow creating too many TOTPs" do
      Fabricate(:user_second_factor_totp, user: user1)

      create_totp
      token = ROTP::TOTP.new(server_session["staged-totp-#{user1.id}"]).now

      stub_const(UserSecondFactor, "MAX_TOTPS_PER_USER", 1) do
        post "/users/enable_second_factor_totp.json",
             params: {
               name: "test",
               second_factor_token: token,
             }
      end

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(I18n.t("login.too_many_authenticators"))

      expect(user1.user_second_factors.count).to eq(1)
    end

    it "doesn't allow the TOTP name to exceed the limit" do
      create_totp
      token = ROTP::TOTP.new(server_session["staged-totp-#{user1.id}"]).now

      post "/users/enable_second_factor_totp.json",
           params: {
             name: "a" * (UserSecondFactor::MAX_NAME_LENGTH + 1),
             second_factor_token: token,
           }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(
        "Name is too long (maximum is 300 characters)",
      )

      expect(user1.user_second_factors.count).to eq(0)
    end
  end

  describe "#update_second_factor" do
    fab!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user1) }

    context "when not logged in" do
      it "requires authentication" do
        put "/users/second_factor.json"

        expect(response.status).to eq(403)
      end
    end

    context "when logged in" do
      before { sign_in(user1) }

      context "when user has totp setup" do
        context "when token is missing" do
          it "returns the right response" do
            put "/users/second_factor.json",
                params: {
                  disable: "true",
                  second_factor_target: UserSecondFactor.methods[:totp],
                  id: user_second_factor.id,
                }

            expect(response.status).to eq(403)
          end
        end

        context "when token is valid" do
          before { stub_server_session_confirmed }

          it "renames the user's second factor" do
            put "/users/second_factor.json",
                params: {
                  name: "renamed",
                  second_factor_target: UserSecondFactor.methods[:totp],
                  id: user_second_factor.id,
                }

            expect(response.status).to eq(200)
            expect(user1.reload.user_second_factors.totps.first.name).to eq("renamed")
          end

          it "disables the user's second factor" do
            put "/users/second_factor.json",
                params: {
                  disable: "true",
                  second_factor_target: UserSecondFactor.methods[:totp],
                  id: user_second_factor.id,
                }

            expect(response.status).to eq(200)
            expect(user1.reload.user_second_factors.totps.first).to eq(nil)
          end
        end
      end

      context "when user is updating backup codes" do
        context "when token is missing" do
          it "returns the right response" do
            put "/users/second_factor.json",
                params: {
                  second_factor_target: UserSecondFactor.methods[:backup_codes],
                }

            expect(response.status).to eq(403)
          end
        end

        context "when token is valid" do
          before { stub_server_session_confirmed }

          it "disables the user's backup codes" do
            put "/users/second_factor.json",
                params: {
                  second_factor_target: UserSecondFactor.methods[:backup_codes],
                  disable: "true",
                }

            expect(response.status).to eq(200)
            expect(user1.reload.user_second_factors.backup_codes).to be_empty
          end
        end
      end
    end
  end

  describe "#create_second_factor_backup" do
    fab!(:user_second_factor) { Fabricate(:user_second_factor_totp, user: user1) }

    context "when not logged in" do
      it "requires authentication" do
        put "/users/second_factors_backup.json",
            params: {
              second_factor_token: "wrongtoken",
              second_factor_method: UserSecondFactor.methods[:totp],
            }

        expect(response.status).to eq(403)
      end
    end

    context "when logged in" do
      before { sign_in(user1) }

      describe "create 2fa request" do
        it "fails when the session is unconfirmed" do
          put "/users/second_factors_backup.json"

          expect(response.status).to eq(403)
        end

        describe "when local logins are disabled" do
          it "rejects backup-code creation when local logins are disabled" do
            SiteSetting.enable_local_logins = false

            put "/users/second_factors_backup.json"

            expect(response.status).to eq(403)
            expect(response.parsed_body["error_type"]).to eq(
              "second_factor_external_login_required",
            )
          end
        end

        describe "when SSO is enabled" do
          it "rejects backup-code creation when SSO is enabled" do
            SiteSetting.discourse_connect_url = "http://someurl.com"
            SiteSetting.discourse_connect_secret = "x" * 10
            SiteSetting.enable_discourse_connect = true

            put "/users/second_factors_backup.json"

            expect(response.status).to eq(404)
          end
        end

        it "succeeds on a confirmed session" do
          stub_server_session_confirmed

          put "/users/second_factors_backup.json"

          expect(response.status).to eq(200)

          response_body = response.parsed_body

          # we use SecureRandom.hex(16) for backup codes, ensure this continues to be the case
          expect(response_body["backup_codes"].map(&:length)).to eq([32] * 10)
        end
      end
    end
  end

  describe "#create_second_factor_security_key" do
    it "stores the challenge in the session and returns challenge data, user id, and supported algorithms" do
      create_second_factor_security_key
      response_parsed = response.parsed_body
      expect(response_parsed["challenge"]).to eq(DiscourseWebauthn.challenge(user1, server_session))
      expect(response_parsed["rp_id"]).to eq(DiscourseWebauthn.rp_id)
      expect(response_parsed["rp_name"]).to eq(DiscourseWebauthn.rp_name)
      expect(response_parsed["user_secure_id"]).to eq(
        user1.reload.create_or_fetch_secure_identifier,
      )
      expect(response_parsed["supported_algorithms"]).to eq(
        ::DiscourseWebauthn::SUPPORTED_ALGORITHMS,
      )
    end

    it "doesn't create a challenge if the user has the maximum number allowed of security keys" do
      Fabricate(:user_security_key_with_random_credential, user: user1)
      stub_const(UserSecurityKey, "MAX_KEYS_PER_USER", 1) { create_second_factor_security_key }
      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(I18n.t("login.too_many_security_keys"))
    end

    context "if the user has security key credentials already" do
      fab!(:user_security_key) { Fabricate(:user_security_key_with_random_credential, user: user1) }

      it "returns those existing active credentials" do
        create_second_factor_security_key
        response_parsed = response.parsed_body
        expect(response_parsed["existing_active_credential_ids"]).to eq(
          [user_security_key.credential_id],
        )
      end
    end
  end

  describe "#register_second_factor_security_key" do
    before do
      simulate_localhost_webauthn_challenge
      DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
    end

    context "when creation parameters are valid" do
      it "creates a security key for the user" do
        create_second_factor_security_key
        _response_parsed = response.parsed_body

        post "/u/register_second_factor_security_key.json",
             params: valid_security_key_create_post_data

        expect(user1.security_keys.count).to eq(1)
        expect(user1.security_keys.last.credential_id).to eq(
          valid_security_key_create_post_data[:rawId],
        )
        expect(user1.security_keys.last.name).to eq(valid_security_key_create_post_data[:name])
      end

      it "doesn't allow creating too many security keys" do
        create_second_factor_security_key
        _response_parsed = response.parsed_body

        Fabricate(:user_security_key_with_random_credential, user: user1)

        stub_const(UserSecurityKey, "MAX_KEYS_PER_USER", 1) do
          post "/u/register_second_factor_security_key.json",
               params: valid_security_key_create_post_data
        end

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("login.too_many_security_keys"))

        expect(user1.security_keys.count).to eq(1)
      end

      it "doesn't allow the security key name to exceed the limit" do
        create_second_factor_security_key
        _response_parsed = response.parsed_body

        post "/u/register_second_factor_security_key.json",
             params:
               valid_security_key_create_post_data.merge(
                 name: "a" * (UserSecurityKey::MAX_NAME_LENGTH + 1),
               )

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          "Name is too long (maximum is 300 characters)",
        )

        expect(user1.security_keys.count).to eq(0)
      end
    end

    context "when the creation parameters are invalid" do
      it "shows a security key error and does not create a key" do
        create_second_factor_security_key
        _response_parsed = response.parsed_body

        post "/u/register_second_factor_security_key.json",
             params: {
               id: "bad id",
               rawId: "bad rawId",
               type: "public-key",
               attestation: "bad attestation",
               clientData: Base64.encode64('{"bad": "json"}'),
               name: "My Bad Key",
             }

        expect(user1.security_keys.count).to eq(0)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("webauthn.validation.invalid_type_error"),
        )
      end
    end
  end

  describe "#disable_second_factor" do
    context "when logged in with server session" do
      before do
        sign_in(user1)
        stub_server_session_confirmed
      end

      context "when user has a registered totp and security key" do
        before do
          _totp_second_factor = Fabricate(:user_second_factor_totp, user: user1)
          _security_key_second_factor =
            Fabricate(
              :user_security_key,
              user: user1,
              factor_type: UserSecurityKey.factor_types[:second_factor],
            )
          Fabricate(:passkey_with_random_credential, user: user1)
        end

        it "disables all TOTP factors and security keys but preserves passkeys" do
          expect_enqueued_with(
            job: :critical_user_email,
            args: {
              type: :account_second_factor_disabled,
              user_id: user1.id,
            },
          ) do
            put "/u/disable_second_factor.json"

            expect(response.status).to eq(200)

            expect(user1.reload.user_second_factors).to be_empty
            expect(user1.second_factor_security_keys).to be_empty
            expect(user1.security_keys.length).to eq(1)
            expect(user1.security_keys[0].factor_type).to eq(
              UserSecurityKey.factor_types[:first_factor],
            )
            expect(user1.passkey_credential_ids.length).to eq(1)
          end
        end
      end
    end
  end

  describe "#create_passkey" do
    before do
      SiteSetting.enable_passkeys = true
      stub_server_session_confirmed
    end

    it "fails if user is not logged in" do
      post "/u/create_passkey.json"

      expect(response.status).to eq(403)
    end

    it "fails if session is not confirmed" do
      UsersController.any_instance.unstub(:server_session_confirmed?)
      sign_in(user1)
      post "/u/create_passkey.json"

      expect(response.status).to eq(403)
    end

    it "stores the challenge in the session and returns challenge data, user id, and supported algorithms" do
      sign_in(user1)
      post "/u/create_passkey.json"

      response_parsed = response.parsed_body
      expect(response_parsed["challenge"]).to eq(DiscourseWebauthn.challenge(user1, server_session))
      expect(response_parsed["rp_id"]).to eq(DiscourseWebauthn.rp_id)
      expect(response_parsed["rp_name"]).to eq(DiscourseWebauthn.rp_name)
      expect(response_parsed["user_secure_id"]).to eq(user1.reload.secure_identifier)
      expect(response_parsed["supported_algorithms"]).to eq(
        ::DiscourseWebauthn::SUPPORTED_ALGORITHMS,
      )
    end

    context "when user has a passkey" do
      fab!(:user_security_key) { Fabricate(:passkey_with_random_credential, user: user1) }

      it "returns existing active credentials" do
        sign_in(user1)
        post "/u/create_passkey.json"

        response_parsed = response.parsed_body
        expect(response_parsed["existing_passkey_credential_ids"]).to eq(
          [user_security_key.credential_id],
        )
      end
    end
  end

  describe "#rename_passkey" do
    before { SiteSetting.enable_passkeys = true }

    it "fails if no user is logged in" do
      put "/u/rename_passkey/NONE.json"

      expect(response.status).to eq(403)
    end

    it "fails if no name parameter is provided" do
      sign_in(user1)
      put "/u/rename_passkey/ID.json"

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"][0]).to eq(
        "param is missing or the value is empty or invalid: name",
      )
    end

    it "fails if key is invalid" do
      sign_in(user1)
      put "/u/rename_passkey/ID.json", params: { name: "new name" }

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"][0]).to include(
        "You supplied invalid parameters to the request: id",
      )
    end

    context "with an existing passkey" do
      fab!(:passkey) do
        Fabricate(:passkey_with_random_credential, user: user1, name: "original name")
      end

      it "renames the key" do
        sign_in(user1)
        put "/u/rename_passkey/#{passkey.id}.json", params: { name: "new name" }

        expect(response.status).to eq(200)
        expect(passkey.reload.name).to eq("new name")
      end

      it "does not let an admin delete a passkey associated with user1" do
        sign_in(admin)

        put "/u/rename_passkey/#{passkey.id}.json", params: { name: "new name" }

        expect(passkey.reload.name).to eq("original name")
      end

      it "does not rename a second-factor security key" do
        security_key =
          Fabricate(:user_security_key_with_random_credential, user: user1, name: "YubiKey")

        sign_in(user1)
        put "/u/rename_passkey/#{security_key.id}.json", params: { name: "new name" }

        expect(response.status).to eq(400)
        expect(security_key.reload.name).to eq("YubiKey")
      end
    end
  end

  describe "#delete_passkey" do
    before { SiteSetting.enable_passkeys = true }

    fab!(:passkey) { Fabricate(:passkey_with_random_credential, user: user1) }

    it "fails if user does not have a confirmed session" do
      sign_in(user1)
      delete "/u/delete_passkey/#{passkey.id}.json"
      expect(response.status).to eq(403)
    end

    context "with a confirmed session" do
      before { stub_server_session_confirmed }

      it "fails if user is not logged in" do
        delete "/u/delete_passkey/#{passkey.id}.json"
        expect(response.status).to eq(403)
      end

      it "deletes the key" do
        sign_in(user1)
        delete "/u/delete_passkey/#{passkey.id}.json"
        expect(response.status).to eq(200)
        expect(user1.passkey_credential_ids).to eq([])
      end

      it "does not delete a second-factor security key" do
        security_key = Fabricate(:user_security_key_with_random_credential, user: user1)

        sign_in(user1)
        expect do delete "/u/delete_passkey/#{security_key.id}.json" end.not_to change(
          UserSecurityKey,
          :count,
        )
        expect(response.status).to eq(200)
      end

      it "does not let an admin delete a passkey associated with user1" do
        sign_in(admin)
        delete "/u/delete_passkey/#{passkey.id}.json"
        expect(response.status).to eq(200)

        expect(user1.passkey_credential_ids[0]).to eq(passkey.credential_id)
      end

      context "with second passkey" do
        fab!(:second_passkey) { Fabricate(:passkey_with_random_credential, user: user1) }
        it "fails removing the last passkey if the user has neither password nor associated accounts" do
          user1.user_password = nil
          allow(user1).to receive(:associated_accounts).and_return([])

          sign_in(user1)
          expect(user1.passkey_credential_ids.length).to eq(2)

          #succeeds removing the first passkey since there's still a second one
          delete "/u/delete_passkey/#{passkey.id}.json"
          expect(response.status).to eq(200)
          expect(user1.passkey_credential_ids.length).to eq(1)

          delete "/u/delete_passkey/#{second_passkey.id}.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("user.cannot_remove_all_auth"))
          expect(user1.passkey_credential_ids.length).to eq(1)
        end
      end
    end
  end

  describe "#update_security_key" do
    fab!(:security_key) { Fabricate(:user_security_key_with_random_credential, user: user1) }

    it "fails if user is not logged in" do
      put "/u/security_key.json", params: { id: security_key.id, disable: "true" }
      expect(response.status).to eq(403)
    end

    it "fails if user does not have a confirmed session" do
      sign_in(user1)
      put "/u/security_key.json", params: { id: security_key.id, disable: "true" }
      expect(response.status).to eq(403)
    end

    context "with a confirmed session" do
      before do
        stub_server_session_confirmed
        sign_in(user1)
      end

      it "does not modify a first-factor passkey" do
        passkey = Fabricate(:passkey_with_random_credential, user: user1, name: "Original name")

        put "/u/security_key.json", params: { id: passkey.id, name: "new name", disable: "true" }

        expect(response).to have_http_status(:bad_request)
        expect(passkey.reload).to have_attributes(name: "Original name", enabled: true)
      end

      it "returns 400 for an invalid security key id" do
        put "/u/security_key.json", params: { id: 0, disable: "true" }
        expect(response.status).to eq(400)
      end

      it "does not allow modifying another user's security key" do
        sign_in(admin)
        put "/u/security_key.json", params: { id: security_key.id, name: "hacked" }
        expect(response.status).to eq(400)
        expect(security_key.reload.name).not_to eq("hacked")
      end

      it "disables the security key" do
        put "/u/security_key.json", params: { id: security_key.id, disable: "true" }
        expect(response.status).to eq(200)
        expect(security_key.reload.enabled).to eq(false)
      end

      it "renames the security key" do
        put "/u/security_key.json", params: { id: security_key.id, name: "new name" }
        expect(response.status).to eq(200)
        expect(security_key.reload.name).to eq("new name")
      end
    end
  end

  describe "#register_passkey" do
    before do
      SiteSetting.enable_passkeys = true
      DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
    end

    it "fails if user is not logged in" do
      stub_server_session_confirmed
      post "/u/register_passkey.json"

      expect(response.status).to eq(403)
    end

    it "fails if session is not confirmed" do
      sign_in(user1)
      post "/u/register_passkey.json"
      expect(response.status).to eq(403)
    end

    context "with a valid key" do
      let(:attestation) do
        "o2NmbXRkbm9uZWdhdHRTdG10oGhhdXRoRGF0YVikSZYN5YgOjGh0NBcPZHZgW4/krrmihjLHmVzzuoMdl2NFAAAAAK3OAAI1vMYKZIsLJfHwVQMAICRXq4sFZ9XpWZOzfJ8EguJmoEPMzNVyFMUWQfT5u1QzpQECAyYgASFYILjOiAHAwNrXkCk/tmyYRiE87QyV/15wUvhcXhr1JfwtIlggClQywgQvSxTsqV/FSK0cNHTTmuwfzzREqE6eLDmPxmI="
      end
      let(:valid_client_param) { passkey_client_data_param("webauthn.create") }
      let(:invalid_client_param) { passkey_client_data_param("webauthn.get") }

      before do
        sign_in(user1)
        stub_server_session_confirmed
        simulate_localhost_passkey_challenge
      end

      it "registers the passkey" do
        post "/u/register_passkey.json",
             params: {
               name: "My Passkey",
               attestation: attestation,
               clientData: Base64.encode64(valid_client_param.to_json),
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["name"]).to eq("My Passkey")
        expect(user1.passkey_credential_ids).to eq([valid_passkey_data[:credential_id]])
      end

      it "does not register a passkey with the wrong webauthn type" do
        post "/u/register_passkey.json",
             params: {
               name: "My Passkey",
               attestation: attestation,
               clientData: Base64.encode64(invalid_client_param.to_json),
             }

        expect(response.status).to eq(401)
        expect(response.parsed_body["errors"][0]).to eq(
          I18n.t("webauthn.validation.invalid_type_error"),
        )
      end
    end
  end

  describe "#revoke_account" do
    it "errors for unauthorised users" do
      post "/u/#{user1.username}/preferences/revoke-account.json",
           params: {
             provider_name: "facebook",
           }
      expect(response.status).to eq(403)

      sign_in(another_user)

      post "/u/#{user1.username}/preferences/revoke-account.json",
           params: {
             provider_name: "facebook",
           }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      before { sign_in(user1) }

      it "returns an error when there is no matching account" do
        post "/u/#{user1.username}/preferences/revoke-account.json",
             params: {
               provider_name: "facebook",
             }
        expect(response.status).to eq(404)
      end

      context "with fake provider" do
        let(:authenticator) do
          Class
            .new(Auth::Authenticator) do
              attr_accessor :can_revoke

              def name
                "testprovider"
              end

              def enabled?
                true
              end

              def description_for_user(user)
                "an account"
              end

              def can_revoke?
                can_revoke
              end

              def revoke(user, skip_remote: false)
                true
              end
            end
            .new
        end

        before do
          DiscoursePluginRegistry.register_auth_provider(
            Auth::AuthProvider.new(authenticator: authenticator),
          )
        end

        after { DiscoursePluginRegistry.reset! }

        it "returns an error when revoking is not allowed" do
          authenticator.can_revoke = false

          post "/u/#{user1.username}/preferences/revoke-account.json",
               params: {
                 provider_name: "testprovider",
               }
          expect(response.status).to eq(404)

          authenticator.can_revoke = true
          post "/u/#{user1.username}/preferences/revoke-account.json",
               params: {
                 provider_name: "testprovider",
               }
          expect(response.status).to eq(200)
        end

        it "revokes the account through the external provider" do
          authenticator.can_revoke = true

          post "/u/#{user1.username}/preferences/revoke-account.json",
               params: {
                 provider_name: "testprovider",
               }
          expect(response.status).to eq(200)
        end

        context "with a second provider" do
          let(:second_authenticator) do
            Class
              .new(Auth::ManagedAuthenticator) do
                def name
                  "testprovider2"
                end

                def enabled?
                  true
                end
              end
              .new
          end

          before do
            DiscoursePluginRegistry.register_auth_provider(
              Auth::AuthProvider.new(authenticator: second_authenticator),
            )
            authenticator.can_revoke = true
            user1.user_password = nil
            allow(user1).to receive(:passkey_credential_ids).and_return([])
            user1.user_associated_accounts.create!(
              provider_name: "testprovider2",
              provider_uid: "foo",
            )
          end

          it "fails removing the last associated account if the user has neither password nor passkey" do
            expect(user1.associated_accounts.length).to eq(2)

            #succeeds removing the first account since there's still a second one
            post "/u/#{user1.username}/preferences/revoke-account.json",
                 params: {
                   provider_name: "testprovider2",
                 }

            expect(response.status).to eq(200)
            expect(user1.associated_accounts.length).to eq(1)

            post "/u/#{user1.username}/preferences/revoke-account.json",
                 params: {
                   provider_name: "testprovider",
                 }
            expect(response.parsed_body["message"]).to eq(I18n.t("user.cannot_remove_all_auth"))
            expect(user1.associated_accounts.length).to eq(1)
          end
        end
      end
    end
  end

  describe "#revoke_auth_token" do
    context "while logged in" do
      before { 2.times { sign_in(user1) } }

      it "revokes only the selected device and its push subscription" do
        revoked, current = user1.user_auth_tokens.order(:id)
        Fabricate(:push_subscription, user: user1, user_auth_token: revoked)
        current_push = Fabricate(:push_subscription, user: user1, user_auth_token: current)

        post "/u/#{user1.username}/preferences/revoke-auth-token.json",
             params: {
               token_id: revoked.id,
             }

        expect(response.status).to eq(200)
        expect(user1.user_auth_tokens).to contain_exactly(current)
        expect(user1.push_subscriptions).to contain_exactly(current_push)
      end

      it "checks if token exists" do
        ids = user1.user_auth_tokens.order(:created_at).pluck(:id)

        post "/u/#{user1.username}/preferences/revoke-auth-token.json", params: { token_id: ids[0] }

        expect(response.status).to eq(200)

        post "/u/#{user1.username}/preferences/revoke-auth-token.json", params: { token_id: ids[0] }

        expect(response.status).to eq(400)
      end

      it "does not let user log out of current session" do
        token = UserAuthToken.generate!(user_id: user1.id)
        cookie =
          create_auth_cookie(
            token: token.unhashed_auth_token,
            user_id: user1.id,
            trust_level: user1.trust_level,
            issued_at: 5.minutes.ago,
          )

        post "/u/#{user1.username}/preferences/revoke-auth-token.json",
             params: {
               token_id: token.id,
             },
             headers: {
               "HTTP_COOKIE" => "_t=#{cookie}",
             }

        expect(token.reload.id).to be_present
        expect(response.status).to eq(400)
      end

      it "logs user out from everywhere if token_id is not present" do
        Fabricate(:push_subscription, user: user1)
        other_subscription = Fabricate(:push_subscription, user: another_user)

        post "/u/#{user1.username}/preferences/revoke-auth-token.json"

        expect(response.status).to eq(200)
        expect(user1.user_auth_tokens.count).to eq(0)
        expect(user1.push_subscriptions).to be_empty
        expect(PushSubscription.exists?(other_subscription.id)).to eq(true)
      end

      it "notifies only the target user's sessions when staff log them out from everywhere" do
        sign_in(admin)

        messages =
          MessageBus.track_publish do
            post "/u/#{user1.username}/preferences/revoke-auth-token.json"
          end

        logout_channels = messages.map(&:channel).grep(%r{\A/logout/})
        expect(logout_channels).to contain_exactly("/logout/#{user1.id}")
      end
    end
  end

  describe "#list_second_factors" do
    let(:user) { user1 }

    before { sign_in(user) }

    context "when SSO is enabled" do
      before do
        SiteSetting.discourse_connect_url = "https://discourse.test/sso"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true
      end

      it "does not allow access" do
        post "/u/second_factors.json"
        expect(response.status).to eq(404)
      end
    end

    context "when local logins are not enabled" do
      before { SiteSetting.enable_local_logins = false }

      it "requires a recent external login when external auth 2FA is enabled" do
        post "/u/second_factors.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["external_login_required"]).to eq(true)
      end

      it "does not allow access when enforce_second_factor_on_external_auth is false" do
        SiteSetting.enforce_second_factor_on_external_auth = false

        post "/u/second_factors.json"
        expect(response.status).to eq(404)
      end
    end

    context "when the site settings allow second factors" do
      before do
        SiteSetting.enable_local_logins = true
        SiteSetting.enable_discourse_connect = false
      end

      it "returns unconfirmed session response with available methods when session is not confirmed" do
        user1.update!(password: "acoolpassword")
        user1.activate
        sign_in(user1)

        post "/u/second_factors.json", params: { webauthn_supported: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(
          "success" => "OK",
          "unconfirmed_session" => true,
          "methods" => {
            "password" => true,
            "passkey" => false,
            "email_code" => true,
            "external_providers" => [],
          },
        )
      end

      it "returns empty list for a fresh login session and requires confirmation once expired" do
        freeze_time
        user1.update!(password: "acoolpassword")
        EmailToken.confirm(Fabricate(:email_token, user: user1).token)

        post "/session.json", params: { login: user1.username, password: "acoolpassword" }
        expect(response.status).to eq(200)

        post "/u/second_factors.json"

        expect(response.status).to eq(200)
        response_body = response.parsed_body

        expect(response_body["unconfirmed_session"]).to eq(nil)
        expect(response_body["security_keys"]).to eq([])

        freeze_time 6.minutes.from_now
        post "/u/second_factors.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["unconfirmed_session"]).to eq(true)
      end

      context "when the session is confirmed" do
        fab!(:user) { Fabricate(:user, password: "acoolpassword") }

        it "returns a list of enabled totps and security_key second factors" do
          totp_second_factor = Fabricate(:user_second_factor_totp, user: user)
          security_key_second_factor =
            Fabricate(
              :user_security_key,
              user: user,
              factor_type: UserSecurityKey.factor_types[:second_factor],
            )

          post "/u/confirm-session.json", params: { password: "acoolpassword" }

          post "/u/second_factors.json"

          expect(response.status).to eq(200)
          response_body = response.parsed_body
          expect(response_body["totps"].map { |second_factor| second_factor["id"] }).to include(
            totp_second_factor.id,
          )
          expect(
            response_body["security_keys"].map { |second_factor| second_factor["id"] },
          ).to include(security_key_second_factor.id)
        end
      end
    end
  end

  describe "#confirm_session" do
    let(:user) { user1 }
    let(:password) { "test" }

    before { sign_in(user) }

    context "when SSO is enabled" do
      before do
        SiteSetting.discourse_connect_url = "https://discourse.test/sso"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true
      end

      it "does not allow access" do
        post "/u/confirm-session.json", params: { password: password }
        expect(response.status).to eq(404)
      end
    end

    context "when local logins are not enabled" do
      before { SiteSetting.enable_local_logins = false }

      it "does not allow access" do
        post "/u/confirm-session.json", params: { password: password }
        expect(response.status).to eq(404)
      end
    end

    context "when the site settings allow local logins" do
      before do
        SiteSetting.enable_local_logins = true
        SiteSetting.enable_discourse_connect = false
      end

      context "when params are incorrect" do
        it "returns 400 response if no password, passkey, or email code is supplied" do
          post "/u/confirm-session.json"

          expect(response.status).to eq(400)
          expect(response.parsed_body["errors"][0]).to include(
            "Missing password, passkey, or email code",
          )
        end

        it "returns incorrect response on a wrong password" do
          post "/u/confirm-session.json", params: { password: password }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq("Incorrect password or passkey")
        end
      end

      context "when the password is correct" do
        fab!(:user2) { Fabricate(:user, password: "8555039dd212cc66ec68") }

        it "returns a successful response" do
          sign_in(user2)
          post "/u/confirm-session.json", params: { password: "8555039dd212cc66ec68" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(nil)
        end
      end

      context "with an invalid passkey" do
        it "returns invalid response" do
          post "/u/confirm-session.json", params: { publicKeyCredential: "someboringstring" }

          expect(response.status).to eq(401)

          json = response.parsed_body
          expect(json["errors"][0]).to eq(
            I18n.t("webauthn.validation.malformed_public_key_credential_error"),
          )
        end
      end

      context "with a valid passkey" do
        fab!(:user2, :user)
        let!(:passkey) do
          Fabricate(
            :user_security_key,
            credential_id: valid_passkey_data[:credential_id],
            public_key: valid_passkey_data[:public_key],
            user: user1,
            factor_type: UserSecurityKey.factor_types[:first_factor],
            last_used: nil,
            name: "passkey",
          )
        end

        before do
          DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
          simulate_localhost_passkey_challenge
        end

        it "returns a successful response for the correct user" do
          user1.create_or_fetch_secure_identifier

          post "/u/confirm-session.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(user1.secure_identifier) },
                   ),
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["error"]).to eq(nil)
        end

        it "returns invalid response when key belongs to a different user" do
          sign_in(user2)
          user2.create_or_fetch_secure_identifier

          post "/u/confirm-session.json",
               params: {
                 publicKeyCredential:
                   valid_passkey_auth_data.merge(
                     { userHandle: Base64.strict_encode64(user2.secure_identifier) },
                   ),
               }

          expect(response.status).to eq(401)

          json = response.parsed_body
          expect(json["errors"][0]).to eq(I18n.t("webauthn.validation.ownership_error"))
        end
      end

      context "with email code" do
        before { user1.activate }

        it "sends and verifies an email confirmation code for the current session" do
          post "/u/confirm-session/email-code.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq("success" => "OK", "email" => user1.email)

          enqueued = Jobs::SendSessionConfirmationCode.jobs.last
          expect(enqueued["args"].first["to_address"]).to eq(user1.email)
          code = enqueued["args"].first["code"]

          post "/u/confirm-session.json", params: { login_code: code }
          expect(response.status).to eq(200)
          expect(response.parsed_body["success"]).to eq("OK")

          get "/u/trusted-session.json"
          expect(response.parsed_body["success"]).to eq("OK")

          post "/u/confirm-session.json", params: { login_code: code }
          expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
        end

        it "offers email code and requires 2FA challenge before confirming when 2FA is enabled" do
          [
            -> { Fabricate(:user_second_factor_totp, user: user1) },
            -> do
              Fabricate(
                :user_security_key,
                user: user1,
                factor_type: UserSecurityKey.factor_types[:second_factor],
              )
            end,
            -> { Fabricate(:user_second_factor_backup, user: user1) },
          ].each do |enable_factor|
            user1.user_second_factors.destroy_all
            user1.security_keys.destroy_all
            enable_factor.call

            get "/u/trusted-session.json"
            expect(response.status).to eq(200)
            expect(response.parsed_body.dig("methods", "email_code")).to eq(true)

            post "/u/confirm-session/email-code.json"
            expect(response.status).to eq(200)
            code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]

            post "/u/confirm-session.json",
                 params: {
                   login_code: code,
                   origin: "/u/#{user1.username}/preferences/security",
                 },
                 xhr: true
            expect(response.status).to eq(403)
            nonce = response.parsed_body["second_factor_challenge_nonce"]
            expect(nonce).to be_present

            get "/u/trusted-session.json"
            expect(response.parsed_body["failed"]).to eq("FAILED")

            # Email code was consumed and cannot be reused.
            post "/u/confirm-session.json", params: { login_code: code }, xhr: true
            expect(response.status).to eq(200)
            expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))

            get "/session/2fa.json", params: { nonce: }
            expect(response.status).to eq(200)
            expect(response.parsed_body["description"]).to eq(
              I18n.t("second_factor_auth.actions.confirm_session.description"),
            )
          end
        end

        it "confirms the session after email code verification and TOTP 2FA completion" do
          totp = Fabricate(:user_second_factor_totp, user: user1)
          origin = "/u/#{user1.username}/preferences/security?tab=all"

          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]

          post "/u/confirm-session.json", params: { login_code: code, origin: }, xhr: true
          expect(response.status).to eq(403)
          nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          post "/session/2fa.json",
               params: {
                 nonce:,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)
          expect(response.parsed_body).to include(
            "callback_method" => "POST",
            "callback_path" => "/u/confirm-session/second-factor",
          )

          post response.parsed_body.fetch("callback_path"),
               params: {
                 second_factor_nonce: nonce,
               },
               xhr: true
          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq("redirect_url" => origin)

          get "/u/trusted-session.json"
          expect(response.parsed_body["success"]).to eq("OK")

          # Replay of the consumed nonce is rejected.
          post "/u/confirm-session/second-factor.json",
               params: {
                 second_factor_nonce: nonce,
               },
               xhr: true
          expect(response.status).to eq(404)
        end

        it "confirms the session after email code verification and backup code 2FA completion" do
          Fabricate(:user_second_factor_backup, user: user1)
          origin = "/u/#{user1.username}/preferences/second-factor"

          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]

          post "/u/confirm-session.json", params: { login_code: code, origin: }, xhr: true
          expect(response.status).to eq(403)
          nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          post "/session/2fa.json",
               params: {
                 nonce:,
                 second_factor_method: UserSecondFactor.methods[:backup_codes],
                 second_factor_token: "iAmValidBackupCode",
               },
               xhr: true
          expect(response.status).to eq(200)
          expect(response.parsed_body).to include(
            "callback_method" => "POST",
            "callback_path" => "/u/confirm-session/second-factor",
          )

          post response.parsed_body.fetch("callback_path"),
               params: {
                 second_factor_nonce: nonce,
               },
               xhr: true
          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq("redirect_url" => origin)

          get "/u/trusted-session.json"
          expect(response.parsed_body["success"]).to eq("OK")
        end

        it "requires 2FA completion if 2FA was enabled after the code was issued" do
          post "/u/confirm-session/email-code.json"
          expect(response.status).to eq(200)
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]

          totp = Fabricate(:user_second_factor_totp, user: user1)

          post "/u/confirm-session.json", params: { login_code: code }, xhr: true
          expect(response.status).to eq(403)
          nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          get "/u/trusted-session.json"
          expect(response.parsed_body["failed"]).to eq("FAILED")

          post "/session/2fa.json",
               params: {
                 nonce:,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)

          post "/u/confirm-session/second-factor.json",
               params: {
                 second_factor_nonce: nonce,
               },
               xhr: true
          expect(response.status).to eq(200)

          get "/u/trusted-session.json"
          expect(response.parsed_body["success"]).to eq("OK")
        end

        it "rejects unverified 2FA nonces on confirm-session second-factor completion" do
          Fabricate(:user_second_factor_totp, user: user1)

          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]

          post "/u/confirm-session.json", params: { login_code: code }, xhr: true
          nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          post "/u/confirm-session/second-factor.json",
               params: {
                 second_factor_nonce: nonce,
               },
               xhr: true
          expect(response.status).to eq(401)

          get "/u/trusted-session.json"
          expect(response.parsed_body["failed"]).to eq("FAILED")
        end

        it "rejects nonces from another flow or browser session on confirm-session second-factor completion" do
          totp = Fabricate(:user_second_factor_totp, user: user1)

          # Cross-flow: challenge started for omniauth external session confirmation cannot complete on email-code endpoint.
          OmniAuth.config.test_mode = true
          begin
            enable_auth_provider(:google_oauth2)
            UserAssociatedAccount.create!(
              provider_name: "google_oauth2",
              provider_uid: "12345",
              user_id: user1.id,
            )
            OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
              provider: "google_oauth2",
              uid: "12345",
              info: {
                email: user1.email,
              },
              extra: {
                raw_info: {
                  email_verified: true,
                },
              },
            )
            Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[
              :google_oauth2
            ]

            SiteSetting.enforce_second_factor_on_external_auth = true
            post "/auth/google_oauth2", params: { confirm_session: true }
            get "/auth/google_oauth2/callback"
            oauth_nonce = Rack::Utils.parse_query(URI(response.location).query).fetch("nonce")

            post "/session/2fa.json",
                 params: {
                   nonce: oauth_nonce,
                   second_factor_method: UserSecondFactor.methods[:totp],
                   second_factor_token: totp.totp_object.now,
                 },
                 xhr: true
            expect(response.status).to eq(200)

            post "/u/confirm-session/second-factor.json",
                 params: {
                   second_factor_nonce: oauth_nonce,
                 },
                 xhr: true
            expect(response.status).to eq(404)

            get "/u/trusted-session.json"
            expect(response.parsed_body["failed"]).to eq("FAILED")
          ensure
            Rails.application.env_config["omniauth.auth"] = nil
            OmniAuth.config.mock_auth[:google_oauth2] = nil
            OmniAuth.config.test_mode = false
          end

          # Cross-session: nonce started in this browser cannot be completed from another browser token.
          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]
          post "/u/confirm-session.json", params: { login_code: code }, xhr: true
          email_nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          freeze_time 1.minute.from_now
          post "/session/2fa.json",
               params: {
                 nonce: email_nonce,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)

          another_browser = open_session
          another_browser.post(
            "/u/confirm-session/second-factor.json",
            params: {
              second_factor_nonce: email_nonce,
            },
            xhr: true,
          )
          expect(another_browser.response.status).to eq(403)
        end

        it "rejects completion across different browser tokens for the same user" do
          totp = Fabricate(:user_second_factor_totp, user: user1)

          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]
          post "/u/confirm-session.json", params: { login_code: code }, xhr: true
          nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          post "/session/2fa.json",
               params: {
                 nonce:,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)

          another_browser = open_session
          another_browser.sign_in(user1)
          another_browser.post(
            "/u/confirm-session/second-factor.json",
            params: {
              second_factor_nonce: nonce,
            },
            xhr: true,
          )
          expect(another_browser.response.status).to eq(404)

          get "/u/trusted-session.json"
          expect(response.parsed_body["failed"]).to eq("FAILED")
        end

        it "rejects completion if the user's email changed or email logins were disabled" do
          totp = Fabricate(:user_second_factor_totp, user: user1)

          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]
          post "/u/confirm-session.json", params: { login_code: code }, xhr: true
          nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          post "/session/2fa.json",
               params: {
                 nonce:,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)

          user1.primary_email.update!(email: "changed-#{SecureRandom.hex(4)}@example.com")

          post "/u/confirm-session/second-factor.json",
               params: {
                 second_factor_nonce: nonce,
               },
               xhr: true
          expect(response.status).to eq(403)

          get "/u/trusted-session.json"
          expect(response.parsed_body["failed"]).to eq("FAILED")

          freeze_time 1.minute.from_now
          post "/u/confirm-session/email-code.json"
          code2 = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]
          post "/u/confirm-session.json", params: { login_code: code2 }, xhr: true
          nonce2 = response.parsed_body.fetch("second_factor_challenge_nonce")

          post "/session/2fa.json",
               params: {
                 nonce: nonce2,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)

          SiteSetting.enable_local_logins_via_email = false

          post "/u/confirm-session/second-factor.json",
               params: {
                 second_factor_nonce: nonce2,
               },
               xhr: true
          expect(response.status).to eq(404)

          get "/u/trusted-session.json"
          expect(response.parsed_body["failed"]).to eq("FAILED")
        end

        it "ignores unsafe origin redirects and handles subfolders" do
          totp = Fabricate(:user_second_factor_totp, user: user1)

          %w[https://evil.com/x //evil.com /login /session/2fa].each do |unsafe_origin|
            post "/u/confirm-session/email-code.json"
            code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]

            post "/u/confirm-session.json",
                 params: {
                   login_code: code,
                   origin: unsafe_origin,
                 },
                 xhr: true
            nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

            freeze_time 1.minute.from_now
            post "/session/2fa.json",
                 params: {
                   nonce:,
                   second_factor_method: UserSecondFactor.methods[:totp],
                   second_factor_token: totp.totp_object.now,
                 },
                 xhr: true
            expect(response.status).to eq(200)

            post "/u/confirm-session/second-factor.json",
                 params: {
                   second_factor_nonce: nonce,
                 },
                 xhr: true
            expect(response.status).to eq(200)
            expect(response.parsed_body["redirect_url"]).to eq("/")
          end

          set_subfolder "/forum"

          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]
          post "/u/confirm-session.json",
               params: {
                 login_code: code,
                 origin: "/forum/u/#{user1.username}/preferences/security",
               },
               env: {
                 "SCRIPT_NAME" => "/forum",
               },
               xhr: true
          nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

          freeze_time 1.minute.from_now
          post "/session/2fa.json",
               params: {
                 nonce:,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)
          expect(response.parsed_body["callback_path"]).to eq(
            "/forum/u/confirm-session/second-factor",
          )

          post "/u/confirm-session/second-factor.json",
               params: {
                 second_factor_nonce: nonce,
               },
               xhr: true
          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_url"]).to eq(
            "/forum/u/#{user1.username}/preferences/security",
          )

          post "/u/confirm-session/email-code.json"
          code2 = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]
          post "/u/confirm-session.json",
               params: {
                 login_code: code2,
                 origin: "/u/#{user1.username}/preferences/security",
               },
               env: {
                 "SCRIPT_NAME" => "/forum",
               },
               xhr: true
          nonce2 = response.parsed_body.fetch("second_factor_challenge_nonce")

          freeze_time 1.minute.from_now
          post "/session/2fa.json",
               params: {
                 nonce: nonce2,
                 second_factor_method: UserSecondFactor.methods[:totp],
                 second_factor_token: totp.totp_object.now,
               },
               xhr: true
          expect(response.status).to eq(200)

          post "/u/confirm-session/second-factor.json",
               params: {
                 second_factor_nonce: nonce2,
               },
               xhr: true
          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_url"]).to eq("/forum")
        end

        it "rejects wrong codes, expires after MAX_ATTEMPTS, and rejects login/password-reset codes" do
          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]
          wrong_code = code == "000000" ? "000001" : "000000"

          EmailLoginCode::MAX_ATTEMPTS.times do
            post "/u/confirm-session.json", params: { login_code: wrong_code }
            expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
          end

          post "/u/confirm-session.json", params: { login_code: code }
          expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))

          login_code = EmailLoginCode.generate!(email: user1.email, purpose: :login)
          post "/u/confirm-session.json", params: { login_code: login_code.code }
          expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
        end

        it "does not accept a code issued in a different session" do
          post "/u/confirm-session/email-code.json"
          code = Jobs::SendSessionConfirmationCode.jobs.last["args"].first["code"]

          reset!
          sign_in(user1)

          post "/u/confirm-session.json", params: { login_code: code }
          expect(response.parsed_body["error"]).to eq(I18n.t("email_login_code.invalid_code"))
        end

        it "returns 404 when enable_local_logins_via_email is false" do
          SiteSetting.enable_local_logins_via_email = false

          post "/u/confirm-session/email-code.json"
          expect(response.status).to eq(404)

          post "/u/confirm-session.json", params: { login_code: "123456" }
          expect(response.status).to eq(404)
        end

        it "rate limits email code requests" do
          RateLimiter.enable

          3.times do
            post "/u/confirm-session/email-code.json"
            expect(response.status).to eq(200)
          end

          post "/u/confirm-session/email-code.json"
          expect(response.status).to eq(429)
        end

        it "returns 404 when the user email is not confirmed" do
          unconfirmed_user = Fabricate(:user)
          sign_in(unconfirmed_user)

          post "/u/confirm-session/email-code.json"
          expect(response.status).to eq(404)
        end
      end
    end
  end

  describe "#trusted_session" do
    it "returns 403 for anons" do
      get "/u/trusted-session.json"
      expect(response.status).to eq(403)
    end

    it "responds with a 'failed' result and available methods by default" do
      user1.update!(password: "8555039dd212cc66ec68")
      user1.activate
      sign_in(user1)

      get "/u/trusted-session.json", params: { webauthn_supported: false }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        "failed" => "FAILED",
        "methods" => {
          "password" => true,
          "passkey" => false,
          "email_code" => true,
          "external_providers" => [],
        },
      )
    end

    it "responds with 'success' during a fresh local login and 'failed' after it expires" do
      freeze_time
      user2 = Fabricate(:user, password: "8555039dd212cc66ec68")
      EmailToken.confirm(Fabricate(:email_token, user: user2).token)

      post "/session.json", params: { login: user2.username, password: "8555039dd212cc66ec68" }
      expect(response.status).to eq(200)

      get "/u/trusted-session.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq("OK")

      freeze_time 6.minutes.from_now
      get "/u/trusted-session.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["failed"]).to eq("FAILED")
    end

    it "responds with 'success' on a confirmed session" do
      user2 = Fabricate(:user, password: "8555039dd212cc66ec68")
      sign_in(user2)

      post "/u/confirm-session.json", params: { password: "8555039dd212cc66ec68" }
      expect(response.status).to eq(200)

      get "/u/trusted-session.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq("OK")
    end

    it "returns 'failed' for API requests even if user has a confirmed browser session" do
      user2 = Fabricate(:user, password: "8555039dd212cc66ec68")
      api_key = Fabricate(:api_key, user: user2)

      get "/u/trusted-session.json",
          headers: {
            "Api-Key" => api_key.key,
            "Api-Username" => user2.username,
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["failed"]).to eq("FAILED")
    end
  end

  def create_second_factor_security_key
    sign_in(user1)
    stub_server_session_confirmed
    post "/u/create_second_factor_security_key.json"
  end

  def stub_server_session_confirmed
    UsersController.any_instance.stubs(:server_session_confirmed?).returns(true)
  end
end
