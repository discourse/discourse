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

  describe "#full account registration flow" do
    let(:server_session) { request.server_session }

    it "handles the honeypot and challenge fields" do
      get "/session/hp.json"
      expect(response.status).to eq(200)

      json = response.parsed_body

      params = {
        email: "jane@jane.com",
        name: "jane",
        username: "jane",
        password_confirmation: json["value"],
        challenge: json["challenge"].reverse,
        password: SecureRandom.hex,
      }

      expect(server_session[UsersController::HONEYPOT_KEY]).to eq(json["value"])
      expect(server_session[UsersController::CHALLENGE_KEY]).to eq(json["challenge"])

      post "/u.json", params: params

      expect(response.status).to eq(200)

      jane = User.find_by(username: "jane")

      expect(jane.email).to eq("jane@jane.com")

      expect(server_session[UsersController::HONEYPOT_KEY]).to eq(nil)
      expect(server_session[UsersController::CHALLENGE_KEY]).to eq(nil)
    end
  end

  describe "#perform_account_activation" do
    let(:email_token) { Fabricate(:email_token, user: user_deferred) }

    before { UsersController.any_instance.stubs(:honeypot_or_challenge_fails?).returns(false) }

    context "with inexistent token" do
      it "return 404" do
        put "/u/activate-account/123abc"
        expect(response.status).to eq(422)
      end
    end

    context "with invalid token" do
      it "return 404" do
        put "/u/activate-account/123%2f%252e"
        expect(response.status).to eq(404)
      end
    end

    context "with valid token" do
      context "with welcome message" do
        it "enqueues a welcome message if the user object indicates so" do
          SiteSetting.send_welcome_message = true
          user_deferred.update(active: false)
          put "/u/activate-account/#{email_token.token}"
          expect(response.status).to eq(200)
          expect(Jobs::SendSystemMessage.jobs.size).to eq(1)
          expect(Jobs::SendSystemMessage.jobs.first["args"].first["message_type"]).to eq(
            "welcome_user",
          )
        end

        it "doesn't enqueue the welcome message if the object returns false" do
          user_deferred.update(active: true)
          put "/u/activate-account/#{email_token.token}"
          expect(response.status).to eq(200)
          expect(Jobs::SendSystemMessage.jobs.size).to eq(0)
        end
      end

      context "when the admin IP allowlist is enabled" do
        before do
          user_deferred.update!(admin: true, active: false)
          SiteSetting.use_admin_ip_allowlist = true
          ScreenedIpAddress.all.destroy_all
          Fabricate(
            :screened_ip_address,
            ip_address: "198.51.100.7",
            action_type: ScreenedIpAddress.actions[:allow_admin],
          )
        end

        it "does not log in the admin from an IP outside the allowlist" do
          put "/u/activate-account/#{email_token.token}",
              headers: {
                "REMOTE_ADDR" => "203.0.113.9",
              }

          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to eq(
            [I18n.t("login.admin_not_allowed_from_ip_address", username: user_deferred.username)],
          )
          expect(session[:current_user_id]).to be_blank
        end

        it "does not log in an account that login promotes from a developer email" do
          user_deferred.update!(admin: false)
          Rails.configuration.stubs(:developer_emails).returns([user_deferred.email])

          put "/u/activate-account/#{email_token.token}",
              headers: {
                "REMOTE_ADDR" => "203.0.113.9",
              }

          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to eq(
            [I18n.t("login.admin_not_allowed_from_ip_address", username: user_deferred.username)],
          )
          expect(session[:current_user_id]).to be_blank
          expect(user_deferred.reload.admin?).to eq(false)
        end

        it "logs in an account promoted from a developer email at an IP inside the allowlist" do
          user_deferred.update!(admin: false)
          Rails.configuration.stubs(:developer_emails).returns([user_deferred.email])

          put "/u/activate-account/#{email_token.token}",
              headers: {
                "REMOTE_ADDR" => "198.51.100.7",
              }

          expect(response.status).to eq(200)
          expect(session[:current_user_id]).to eq(user_deferred.id)
          expect(user_deferred.reload.admin?).to eq(true)
        end

        it "logs in the admin from an IP inside the allowlist" do
          put "/u/activate-account/#{email_token.token}",
              headers: {
                "REMOTE_ADDR" => "198.51.100.7",
              }

          expect(response.status).to eq(200)
          expect(session[:current_user_id]).to eq(user_deferred.id)
        end
      end

      context "with honeypot" do
        it "raises an error if the honeypot is invalid" do
          UsersController.any_instance.stubs(:honeypot_or_challenge_fails?).returns(true)
          put "/u/activate-account/#{email_token.token}"
          expect(response.status).to eq(403)
        end
      end

      context "with response" do
        it "correctly logs on user" do
          email_token

          events = DiscourseEvent.track_events { put "/u/activate-account/#{email_token.token}" }

          expect(events.map { |event| event[:event_name] }).to contain_exactly(
            :user_confirmed_email,
            :user_first_logged_in,
            :user_logged_in,
          )

          expect(response.status).to eq(200)

          data = JSON.parse(response.body)
          expect(data["needs_approval"]).to eq(false)

          expect(session[:current_user_id]).to be_present
        end
      end

      context "when the user has a second factor enabled" do
        before { user_deferred.update!(active: false) }

        it "activates the account without logging in a user with TOTP" do
          Fabricate(:user_second_factor_totp, user: user_deferred)

          put "/u/activate-account/#{email_token.token}"

          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq("/login")
          expect(session[:current_user_id]).to be_blank
          expect(user_deferred.reload.active).to eq(true)
        end

        it "still requires a fresh login on an external-only site" do
          SiteSetting.enable_local_logins = false
          Fabricate(:user_second_factor_totp, user: user_deferred)

          expect { put "/u/activate-account/#{email_token.token}" }.not_to change(
            UserAuthToken,
            :count,
          )
          expect(response.parsed_body["redirect_to"]).to eq("/login")
          expect(user_deferred.reload.active?).to eq(true)
        end

        it "activates the account without logging in a user with only backup codes" do
          Fabricate(:user_second_factor_backup, user: user_deferred)

          put "/u/activate-account/#{email_token.token}"

          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq("/login")
          expect(session[:current_user_id]).to be_blank
          expect(user_deferred.reload.active).to eq(true)
        end

        it "activates the account without logging in a user with a security key" do
          Fabricate(:user_security_key_with_random_credential, user: user_deferred)

          put "/u/activate-account/#{email_token.token}"

          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq("/login")
          expect(session[:current_user_id]).to be_blank
          expect(user_deferred.reload.active).to eq(true)
        end
      end

      context "when user is not approved" do
        before { SiteSetting.must_approve_users = true }

        it "returns the pending-approval response" do
          put "/u/activate-account/#{email_token.token}"
          expect(response.status).to eq(200)

          data = JSON.parse(response.body)
          expect(data["needs_approval"]).to eq(true)

          expect(session[:current_user_id]).to be_blank
        end
      end

      context "when user is already logged in" do
        it "returns 404" do
          sign_in(user1)

          get "/u/activate-account/some-token"

          expect(response.status).to eq(404)
        end
      end
    end

    context "when cookies contains a destination URL" do
      context "when the destination URL has a query" do
        it "redirects to the URL and preserves its query" do
          destination_url = "http://thisisasite.com/somepath?latest=1"
          cookies[:destination_url] = destination_url

          put "/u/activate-account/#{email_token.token}"

          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq(destination_url)
        end
      end

      context "when destination URL doesn't have a query" do
        it "redirects to the URL" do
          destination_url = "http://thisisasite.com/somepath"
          cookies[:destination_url] = destination_url

          put "/u/activate-account/#{email_token.token}"

          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq(destination_url)
        end
      end
    end

    context "when cookies does not contain a destination URL but users was invited to topic" do
      let(:invite) { Fabricate(:invite) }
      let(:topic) { Fabricate(:topic) }

      before do
        TopicInvite.create!(topic: topic, invite: invite)
        Fabricate(:invited_user, invite: invite, user: email_token.user)
        invite.reload
      end

      it "redirects to the topic" do
        put "/u/activate-account/#{email_token.token}"

        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
      end
    end
  end

  describe "#password_reset" do
    let(:token) { SecureRandom.hex }

    context "when login is required" do
      it "returns success" do
        SiteSetting.login_required = true
        get "/u/password-reset/#{token}"
        expect(response.status).to eq(200)
        expect(CGI.unescapeHTML(response.body)).to include(
          I18n.t("password_reset.no_token", base_url: Discourse.base_url),
        )
      end
    end

    context "with missing token" do
      it "disallows login" do
        get "/u/password-reset/#{token}"

        expect(response.status).to eq(200)

        expect(CGI.unescapeHTML(response.body)).to include(
          I18n.t("password_reset.no_token", base_url: Discourse.base_url),
        )

        expect(response.body).to_not have_tag(:script, with: { src: "/assets/application.js" })

        expect(session[:current_user_id]).to be_blank
      end

      it "responds with proper error message" do
        get "/u/password-reset/#{token}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["message"]).to eq(
          I18n.t("password_reset.no_token", base_url: Discourse.base_url),
        )
        expect(session[:current_user_id]).to be_blank
      end
    end

    context "with invalid token" do
      it "disallows login" do
        get "/u/password-reset/ev!l_trout@!"

        expect(response.status).to eq(200)

        expect(CGI.unescapeHTML(response.body)).to include(
          I18n.t("password_reset.no_token", base_url: Discourse.base_url),
        )

        expect(response.body).to_not have_tag(:script, with: { src: "/assets/application.js" })

        expect(session[:current_user_id]).to be_blank
      end

      it "responds with proper error message" do
        put "/u/password-reset/evil_trout!.json", params: { password: "awesomeSecretPassword" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["message"]).to eq(
          I18n.t("password_reset.no_token", base_url: Discourse.base_url),
        )
        expect(session[:current_user_id]).to be_blank
      end
    end

    context "with valid token" do
      let!(:user_auth_token) { UserAuthToken.generate!(user_id: user1.id) }
      let!(:email_token) do
        Fabricate(:email_token, user: user1, scope: EmailToken.scopes[:password_reset])
      end

      context "when rendered" do
        it "renders referrer never on get requests" do
          get "/u/password-reset/#{email_token.token}"
          expect(response.status).to eq(200)
          expect(response.body).to include('<meta name="referrer" content="never">')
        end
      end

      it "returns success" do
        events =
          DiscourseEvent.track_events do
            put "/u/password-reset/#{email_token.token}", params: { password: "hg9ow8yhg98o" }
          end

        expect(events.map { |event| event[:event_name] }).to contain_exactly(
          :user_logged_in,
          :user_first_logged_in,
          :user_confirmed_email,
        )

        expect(response.status).to eq(200)
        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          expect(json["password_reset"]).to include(
            '{"is_developer":false,"admin":false,"second_factor_required":false,"security_key_required":false,"backup_enabled":false,"multiple_second_factor_methods":false,"has_connected_apps":false}',
          )
        end

        expect(session["password-#{email_token.token}"]).to be_blank
        expect(UserAuthToken.where(id: user_auth_token.id).count).to eq(0)
      end

      it "removes unverified login methods when the replacement password is invalid" do
        user1.update!(active: false)
        association = Fabricate(:user_associated_account, user: user1, provider_name: "github")
        old_password = "myawesomepassword"
        expect(user1.confirm_password?(old_password)).to eq(true)

        put "/u/password-reset/#{email_token.token}.json", params: { password: "" }

        expect(response.parsed_body["success"]).to eq(false)
        expect(user1.reload).to be_active
        expect(user1.confirm_password?(old_password)).to eq(false)
        expect(UserAssociatedAccount.where(id: association.id)).not_to exist
      end

      it "removes an unverified OAuth login after a successful password reset" do
        user1.update!(active: false)
        association = Fabricate(:user_associated_account, user: user1, provider_name: "github")
        new_password = "another-strong-password"

        put "/u/password-reset/#{email_token.token}.json", params: { password: new_password }

        expect(response.parsed_body["success"]).to eq(true)
        expect(user1.reload.confirm_password?(new_password)).to eq(true)
        expect(UserAssociatedAccount.where(id: association.id)).not_to exist
      end

      it "leaves existing sessions intact when the new password fails validation" do
        put "/u/password-reset/#{email_token.token}.json", params: { password: "abc" }

        expect(response.parsed_body["success"]).to eq(false)
        expect(UserAuthToken.exists?(user_auth_token.id)).to eq(true)
      end

      it "stops private message pushes to previously authorized browsers after a password reset" do
        Fabricate(:push_subscription, user: user1)
        allow(WebPush).to receive(:payload_send)

        put "/u/password-reset/#{email_token.token}.json", params: { password: "hg9ow8yHG32O" }

        expect(response.status).to eq(200)
        expect(user1.reload.confirm_password?("hg9ow8yHG32O")).to eq(true)
        expect(UserAuthToken.exists?(user_auth_token.id)).to eq(false)

        private_post = Fabricate(:private_message_post, recipient: user1)
        Jobs::DeliverPushNotification.new.execute(
          user_id: user1.id,
          bypass_time_window: true,
          payload: {
            notification_type: Notification.types[:private_message],
            topic_id: private_post.topic_id,
            post_id: private_post.id,
            topic_title: private_post.topic.title,
            excerpt: private_post.raw,
            username: private_post.user.username,
            post_url: private_post.url,
          },
        )

        expect(WebPush).not_to have_received(:payload_send)
        expect(user1.push_subscriptions).to be_empty
      end

      describe "authorized apps" do
        fab!(:user_api_key) { Fabricate(:user_api_key, user: user1) }

        it "reports whether the user has authorized apps" do
          get "/u/password-reset/#{email_token.token}.json"

          expect(response.parsed_body["has_connected_apps"]).to eq(true)
        end

        it "keeps authorized apps unless the user asks to revoke them" do
          put "/u/password-reset/#{email_token.token}.json", params: { password: "hg9ow8yHG32O" }

          expect(response.parsed_body["success"]).to eq(true)
          expect(user_api_key.reload.revoked_at).to be_nil
          expect(
            UserHistory
              .where(action: UserHistory.actions[:change_password], target_user_id: user1.id)
              .last
              .details,
          ).to be_nil
        end

        it "revokes authorized apps when requested" do
          other_key = Fabricate(:user_api_key)

          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yHG32O",
                revoke_connected_apps: true,
              }

          expect(response.parsed_body["success"]).to eq(true)
          expect(user_api_key.reload.revoked_at).to be_present
          expect(other_key.reload.revoked_at).to be_nil
          expect(
            UserHistory
              .where(action: UserHistory.actions[:change_password], target_user_id: user1.id)
              .last
              .details,
          ).to eq("revoked_user_api_keys: 1")
        end

        context "with an MCP authorization" do
          fab!(:mcp_client) do
            McpOauthClient.create!(
              client_id: "password-reset-client",
              name: "Password reset client",
              registration_type: "pre_registered",
              trust_state: "approved",
              redirect_uris: ["http://127.0.0.1/callback"],
            )
          end
          fab!(:mcp_authorization) do
            McpOauthAuthorization.create!(
              user: user1,
              client: mcp_client,
              resource: DiscourseMcp.resource_url,
              consented_at: Time.zone.now,
            )
          end

          before do
            McpOauthAccessToken.issue!(authorization: mcp_authorization)
            McpOauthRefreshToken.issue!(authorization: mcp_authorization)
          end

          it "reports MCP authorizations as authorized apps" do
            user_api_key.update!(revoked_at: Time.zone.now)

            get "/u/password-reset/#{email_token.token}.json"

            expect(response.parsed_body["has_connected_apps"]).to eq(true)
          end

          it "keeps MCP authorizations unless the user asks to revoke them" do
            put "/u/password-reset/#{email_token.token}.json", params: { password: "hg9ow8yHG32O" }

            expect(response.parsed_body["success"]).to eq(true)
            expect(mcp_authorization.reload).to be_active
          end

          it "revokes MCP authorizations and their tokens when requested" do
            put "/u/password-reset/#{email_token.token}.json",
                params: {
                  password: "hg9ow8yHG32O",
                  revoke_connected_apps: true,
                }

            expect(response.parsed_body["success"]).to eq(true)
            expect(mcp_authorization.reload).not_to be_active
            expect(mcp_authorization.revoked_reason).to eq("password_reset")
            expect(mcp_authorization.access_tokens.where(revoked_at: nil)).to be_empty
            expect(mcp_authorization.refresh_tokens.where(revoked_at: nil)).to be_empty
            expect(
              UserHistory
                .where(action: UserHistory.actions[:change_password], target_user_id: user1.id)
                .last
                .details,
            ).to eq("revoked_user_api_keys: 1\nrevoked_mcp_authorizations: 1")
          end
        end

        it "leaves expired apps, which the form does not offer to revoke, alone" do
          user_api_key.update!(expires_at: 1.day.ago)

          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yHG32O",
                revoke_connected_apps: true,
              }

          expect(response.parsed_body["success"]).to eq(true)
          expect(user_api_key.reload.revoked_at).to be_nil
        end

        it "keeps authorized apps when the new password is rejected" do
          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "abc",
                revoke_connected_apps: true,
              }

          expect(response.parsed_body["success"]).to eq(false)
          expect(user_api_key.reload.revoked_at).to be_nil
        end
      end

      it "disallows double password reset" do
        put "/u/password-reset/#{email_token.token}", params: { password: "hg9ow8yHG32O" }
        put "/u/password-reset/#{email_token.token}", params: { password: "test123987AsdfXYZ" }
        expect(user1.reload.confirm_password?("hg9ow8yHG32O")).to eq(true)
        expect(user1.user_auth_tokens.count).to eq(1)
      end

      context "when the admin IP allowlist is enabled" do
        before do
          SiteSetting.use_admin_ip_allowlist = true
          ScreenedIpAddress.all.destroy_all
          Fabricate(
            :screened_ip_address,
            ip_address: "198.51.100.7",
            action_type: ScreenedIpAddress.actions[:allow_admin],
          )
          user1.update!(admin: true)
        end

        it "changes the password without logging the admin in from an IP outside the allowlist" do
          Wizard.stubs(:user_requires_completion?).returns(true)
          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yhg98oLongEnough",
              },
              headers: {
                "REMOTE_ADDR" => "203.0.113.9",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["success"]).to eq(true)
          expect(response.parsed_body["requires_approval"]).to eq(false)
          expect(response.parsed_body["login_error"]).to eq(
            I18n.t("login.admin_not_allowed_from_ip_address", username: user1.username),
          )
          expect(response.parsed_body["redirect_to"]).to be_nil
          expect(user1.reload.confirm_password?("hg9ow8yhg98oLongEnough")).to eq(true)
          expect(session[:current_user_id]).to be_blank
        end

        it "does not redirect a denied password reset to the wizard" do
          Wizard.stubs(:user_requires_completion?).returns(true)
          put "/u/password-reset/#{email_token.token}",
              params: {
                password: "hg9ow8yhg98oLongEnough",
              },
              headers: {
                "REMOTE_ADDR" => "203.0.113.9",
              }

          expect(response.status).to eq(200)
          expect(session[:current_user_id]).to be_blank
          expect(user1.reload.confirm_password?("hg9ow8yhg98oLongEnough")).to eq(true)
        end

        it "logs the admin in from an IP inside the allowlist" do
          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yhg98oLongEnough",
              },
              headers: {
                "REMOTE_ADDR" => "198.51.100.7",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["success"]).to eq(true)
          expect(session[:current_user_id]).to eq(user1.id)
        end

        it "logs in a non-admin from an IP outside the allowlist" do
          user1.update!(admin: false)

          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yhg98oLongEnough",
              },
              headers: {
                "REMOTE_ADDR" => "203.0.113.9",
              }

          expect(response.status).to eq(200)
          expect(session[:current_user_id]).to eq(user1.id)
        end
      end

      it "doesn't redirect to wizard on get" do
        user1.update!(admin: true)

        get "/u/password-reset/#{email_token.token}.json"
        expect(response).not_to redirect_to(wizard_path)
      end

      it "redirects to the wizard if you're the first admin" do
        user1.update!(admin: true)

        get "/u/password-reset/#{email_token.token}"
        put "/u/password-reset/#{email_token.token}",
            params: {
              password: "hg9ow8yhg98oadminlonger",
            }
        expect(response).to redirect_to(wizard_path)
      end

      it "sets the users timezone if the param is present" do
        user1.user_option.update!(timezone: nil)

        get "/u/password-reset/#{email_token.token}"
        expect(user1.user_option.timezone).to eq(nil)

        put "/u/password-reset/#{email_token.token}",
            params: {
              password: "hg9ow8yhg98oadminlonger",
              timezone: "America/Chicago",
            }
        expect(user1.user_option.reload.timezone).to eq("America/Chicago")
      end

      it "deletes user associated accounts" do
        SiteSetting.delete_associated_accounts_on_password_reset = true
        UserAssociatedAccount.create(
          user_id: user.id,
          provider_uid: "example0",
          provider_name: "facebook",
        )
        UserAssociatedAccount.create(
          user_id: user1.id,
          provider_uid: "example1",
          provider_name: "facebook",
        )

        get "/u/password-reset/#{email_token.token}"

        expect do
          put "/u/password-reset/#{email_token.token}",
              params: {
                password: "hg9ow8yhg98oadminlonger",
              }
        end.to change { UserAssociatedAccount.count }.by(-1)

        expect(UserAssociatedAccount.count).to eq(1)
      end

      it "logs the password change" do
        get "/u/password-reset/#{email_token.token}"

        expect do
          put "/u/password-reset/#{email_token.token}",
              params: {
                password: "hg9ow8yhg98oadminlonger",
              }
        end.to change { UserHistory.count }.by(1)

        user_history = UserHistory.last
        expect(user_history.target_user_id).to eq(user1.id)
        expect(user_history.action).to eq(UserHistory.actions[:change_password])
      end

      it "doesn't invalidate the token when loading the page" do
        get "/u/password-reset/#{email_token.token}.json"
        expect(response.status).to eq(200)
        expect(email_token.reload.confirmed).to eq(false)
        expect(UserAuthToken.where(id: user_auth_token.id).count).to eq(1)
      end

      it "rejects a password reset after a previewed token is superseded" do
        new_password = "attacker-controlled-password"

        get "/u/password-reset/#{email_token.token}.json"
        expect(response.status).to eq(200)

        post "/session/forgot_password.json", params: { login: user1.username }
        expect(response.status).to eq(200)
        expect(email_token.reload.expired).to eq(true)

        put "/u/password-reset/#{email_token.token}.json", params: { password: new_password }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(false)
        expect(response.parsed_body["message"]).to eq(
          I18n.t("password_reset.no_token", base_url: Discourse.base_url),
        )
        expect(user1.reload.confirm_password?(new_password)).to eq(false)
      end

      context "with rate limiting" do
        before { RateLimiter.enable }

        it "rate limits reset passwords" do
          freeze_time

          6.times do
            put "/u/password-reset/#{email_token.token}",
                params: {
                  second_factor_token: 123_456,
                  second_factor_method: 1,
                }

            expect(response.status).to eq(200)
          end

          put "/u/password-reset/#{email_token.token}",
              params: {
                second_factor_token: 123_456,
                second_factor_method: 1,
              }

          expect(response.status).to eq(429)
        end

        it "rate limits reset passwords by username" do
          freeze_time

          6.times do |x|
            put "/u/password-reset/#{email_token.token}",
                params: {
                  second_factor_token: 123_456,
                  second_factor_method: 1,
                },
                env: {
                  REMOTE_ADDR: "1.2.3.#{x}",
                }

            expect(response.status).to eq(200)
          end

          put "/u/password-reset/#{email_token.token}",
              params: {
                second_factor_token: 123_456,
                second_factor_method: 1,
              },
              env: {
                REMOTE_ADDR: "1.2.3.4",
              }

          expect(response.status).to eq(429)
        end
      end

      context "when 2 factor authentication is required" do
        fab!(:second_factor) { Fabricate(:user_second_factor_totp, user: user1) }

        it "does not change with an invalid token" do
          user1.user_auth_tokens.destroy_all

          get "/u/password-reset/#{email_token.token}"

          expect(response.body).to have_tag("script#data-preloaded") do |element|
            json = JSON.parse(element.current_scope.text)
            expect(json["password_reset"]).to include(
              '{"is_developer":false,"admin":false,"second_factor_required":true,"security_key_required":false,"backup_enabled":false,"multiple_second_factor_methods":false,"has_connected_apps":false}',
            )
          end

          put "/u/password-reset/#{email_token.token}",
              params: {
                password: "hg9ow8yHG32O",
                second_factor_token: "000000",
                second_factor_method: UserSecondFactor.methods[:totp],
              }

          expect(response.body).to include(I18n.t("login.invalid_second_factor_code"))

          user1.reload
          expect(user1.confirm_password?("hg9ow8yHG32O")).not_to eq(true)
          expect(user1.user_auth_tokens.count).not_to eq(1)
        end

        it "changes password with valid 2-factor tokens" do
          get "/u/password-reset/#{email_token.token}"

          put "/u/password-reset/#{email_token.token}",
              params: {
                password: "hg9ow8yHG32O",
                second_factor_token: ROTP::TOTP.new(second_factor.data).now,
                second_factor_method: UserSecondFactor.methods[:totp],
              }

          user1.reload
          expect(response.status).to eq(200)
          expect(user1.confirm_password?("hg9ow8yHG32O")).to eq(true)
          expect(user1.user_auth_tokens.count).to eq(1)
        end
      end

      context "when security key authentication is required" do
        let!(:user_security_key) do
          Fabricate(
            :user_security_key,
            user: user1,
            credential_id: valid_security_key_data[:credential_id],
            public_key: valid_security_key_data[:public_key],
          )
        end

        before do
          simulate_localhost_webauthn_challenge
          DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")

          # store challenge in server session by visiting the email login page
          get "/u/password-reset/#{email_token.token}"
        end

        it "preloads with a security key challenge and allowed credential ids" do
          expect(response.body).to have_tag("script#data-preloaded") do |element|
            json = JSON.parse(element.current_scope.text)
            password_reset = JSON.parse(json["password_reset"])
            expect(password_reset["challenge"]).not_to eq(nil)
            expect(password_reset["allowed_credential_ids"]).to eq(
              [user_security_key.credential_id],
            )
            expect(password_reset["security_key_required"]).to eq(true)
          end
        end

        it "stages a webauthn challenge for the user" do
          expect(DiscourseWebauthn.challenge(user1, request.server_session)).not_to be_blank
        end

        it "changes password with valid security key challenge and authentication" do
          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yHG32O",
                second_factor_token: valid_security_key_auth_post_data,
                second_factor_method: UserSecondFactor.methods[:security_key],
              }

          expect(response.status).to eq(200)
          user1.reload
          expect(user1.confirm_password?("hg9ow8yHG32O")).to eq(true)
          expect(user1.user_auth_tokens.count).to eq(1)
        end

        it "does not change a password if a fake TOTP token is provided" do
          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yHG32O",
                second_factor_token: "blah",
                second_factor_method: UserSecondFactor.methods[:security_key],
              }

          expect(response.status).to eq(200)
          expect(user1.reload.confirm_password?("hg9ow8yHG32O")).to eq(false)
        end

        context "when security key authentication fails" do
          it "shows an error message and does not change password" do
            put "/u/password-reset/#{email_token.token}",
                params: {
                  password: "hg9ow8yHG32O",
                  second_factor_token: {
                    signature: "bad",
                    clientData: "bad",
                    authenticatorData: "bad",
                    credentialId: "bad",
                  },
                  second_factor_method: UserSecondFactor.methods[:security_key],
                }

            expect(response.status).to eq(200)
            expect(response.body).to include(I18n.t("webauthn.validation.not_found_error"))
            expect(user1.reload.confirm_password?("hg9ow8yHG32O")).to eq(false)
          end
        end
      end
    end

    context "with submit change" do
      let(:email_token) do
        Fabricate(:email_token, user: user1, scope: EmailToken.scopes[:password_reset])
      end

      it "fails when the password is blank" do
        put "/u/password-reset/#{email_token.token}.json", params: { password: "" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["errors"]).to be_present
        expect(session[:current_user_id]).to be_blank
      end

      it "fails when the password is too long" do
        put "/u/password-reset/#{email_token.token}.json",
            params: {
              password: ("x" * (User.max_password_length + 1)),
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["errors"]).to be_present
        expect(session[:current_user_id]).to be_blank
      end

      it "logs in the user" do
        put "/u/password-reset/#{email_token.token}.json", params: { password: "ksjafh928r" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["errors"]).to be_blank
        expect(session[:current_user_id]).to be_present
      end

      it "doesn't log in the user when not approved" do
        SiteSetting.must_approve_users = true
        user1.update!(approved: false)

        put "/u/password-reset/#{email_token.token}.json", params: { password: "ksjafh928r" }
        expect(response.parsed_body["errors"]).to be_blank
        expect(session[:current_user_id]).to be_blank
      end

      context "when in staff writes only mode" do
        before { Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY) }

        it "allows staff to reset their password" do
          admin = Fabricate(:admin)
          email_token =
            Fabricate(:email_token, user: admin, scope: EmailToken.scopes[:password_reset])

          put "/u/password-reset/#{email_token.token}.json",
              params: {
                password: "hg9ow8yhg98oadminlonger",
              }

          expect(response.parsed_body["errors"]).to be_blank
          expect(session[:current_user_id]).to eq(admin.id)
        end

        it "doesn't allow non-staff to reset their password" do
          put "/u/password-reset/#{email_token.token}.json", params: { password: "ksjafh928r" }
          expect(response.parsed_body["errors"]).to_not be_blank
          expect(session[:current_user_id]).to be_blank
        end
      end
    end
  end

  describe "#confirm_email_token" do
    let!(:email_token) { Fabricate(:email_token, user: user1) }

    it "token doesn't match any records" do
      get "/u/confirm-email-token/#{SecureRandom.hex}.json"
      expect(response.status).to eq(200)
      expect(email_token.reload.confirmed).to eq(false)
    end

    it "token matches" do
      get "/u/confirm-email-token/#{email_token.token}.json"
      expect(response.status).to eq(200)
      expect(email_token.reload.confirmed).to eq(true)
    end
  end

  describe "#admin_login" do
    it "enqueues mail with admin email" do
      put "/u/admin-login", params: { email: admin.email }
      expect(response.status).to eq(200)
      expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
      args = Jobs::CriticalUserEmail.jobs.first["args"].first
      expect(args["user_id"]).to eq(admin.id)
    end

    it "passes through safe mode" do
      put "/u/admin-login", params: { email: admin.email, use_safe_mode: true }
      expect(response.status).to eq(200)
      expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
      args = Jobs::CriticalUserEmail.jobs.first["args"].first
      expect(args["email_token"]).to end_with("?safe_mode=no_plugins,no_themes")
    end

    context "when email is incorrect" do
      it "doesn't enqueue the mail and returns the same message" do
        expect { put "/u/admin-login", params: { email: "random" } }.to_not change {
          Jobs::CriticalUserEmail.jobs.size
        }

        expect(response.status).to eq(200)
        expect(response.body).to match(I18n.t("admin_login.acknowledgement", email: "random"))
      end
    end

    context "when readonly mode is enabled" do
      before { Discourse.enable_readonly_mode }

      it "enqueues mail with admin email" do
        expect { put "/u/admin-login", params: { email: admin.email } }.to change {
          Jobs::CriticalUserEmail.jobs.size
        }.by(1)

        expect(response.status).to eq(200)
        expect(response.body).to match(I18n.t("admin_login.acknowledgement", email: admin.email))
      end
    end
  end

  describe "#toggle_anon" do
    it "requires login" do
      post "/u/toggle-anon.json"
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    it "allows you to toggle anon if enabled" do
      SiteSetting.allow_anonymous_mode = true

      user = sign_in(Fabricate(:user, trust_level: TrustLevel[1]))

      post "/u/toggle-anon.json"
      expect(response.status).to eq(200)
      expect(session[:current_user_id]).to eq(AnonymousShadowCreator.get(user).id)

      post "/u/toggle-anon.json"
      expect(response.status).to eq(200)
      expect(session[:current_user_id]).to eq(user.id)
    end

    it "does not replay queued anonymous actions on toggle" do
      SiteSetting.allow_anonymous_mode = true
      sign_in(Fabricate(:user, trust_level: TrustLevel[1]))

      AnonymousAction.expects(:consume).never

      post "/u/toggle-anon.json"
      expect(response.status).to eq(200)
    end

    it "does not promote a developer email account switching back from an IP outside the admin IP allowlist" do
      SiteSetting.allow_anonymous_mode = true
      SiteSetting.use_admin_ip_allowlist = true
      Fabricate(
        :screened_ip_address,
        ip_address: "198.51.100.7",
        action_type: ScreenedIpAddress.actions[:allow_admin],
      )
      user = sign_in(Fabricate(:user, trust_level: TrustLevel[1]))
      Rails.configuration.stubs(:developer_emails).returns([user.email])

      2.times { post "/u/toggle-anon.json", headers: { "REMOTE_ADDR" => "203.0.113.9" } }

      expect(response.status).to eq(200)
      expect(session[:current_user_id]).to eq(user.id)
      expect(user.reload.admin?).to eq(false)
    end

    it "does not let an in-flight request with a replaced cookie clear the new session" do
      SiteSetting.allow_anonymous_mode = true
      master = sign_in(Fabricate(:user, trust_level: TrustLevel[1]))
      before_rotation = Rack::Utils.escape(cookies["_t"])
      token = master.user_auth_tokens.sole
      token.update!(auth_token_seen: true)
      expect(token.rotate!).to eq(true)
      after_rotation = create_auth_cookie(token: token.unhashed_auth_token, user_id: master.id)
      old_cookies = [before_rotation, after_rotation]
      old_cookies.each do |old_cookie|
        probe = open_session
        probe.get "/session/current.json", headers: { "HTTP_COOKIE" => "_t=#{old_cookie}" }
        expect(probe.response.parsed_body.dig("current_user", "id")).to eq(master.id)
      end

      post "/u/toggle-anon.json"
      expect(response.status).to eq(200)

      old_cookies.each do |old_cookie|
        stale_request = open_session
        stale_request.get "/session/current.json", headers: { "HTTP_COOKIE" => "_t=#{old_cookie}" }
        expect(stale_request.response.status).to eq(404)
        expect(stale_request.response.headers["Discourse-Logged-Out"]).to be_nil
        stale_request.get "/latest.json", headers: { "HTTP_COOKIE" => "_t=#{old_cookie}" }
        expect(stale_request.response.status).to eq(200)
        expect(stale_request.response.headers["Discourse-Logged-Out"]).to be_nil
        expect(stale_request.response.headers["Set-Cookie"].to_s).not_to include("_t=;")
      end

      get "/session/current.json"
      expect(response.parsed_body.dig("current_user", "id")).to eq(master.reload.shadow_user.id)
    end

    it "keeps the original session and emits no login event if the exchange rolls back" do
      SiteSetting.allow_anonymous_mode = true
      master = sign_in(Fabricate(:user, trust_level: TrustLevel[1]))
      original_cookie = cookies["_t"]

      events =
        DiscourseEvent.track_events(:user_logged_in) do
          User.transaction(requires_new: true) do
            post "/u/toggle-anon.json"
            expect(response.status).to eq(200)
            raise ActiveRecord::Rollback
          end
        end

      expect(events).to be_empty
      expect(cookies["_t"]).to eq(original_cookie)
      get "/session/current.json"
      expect(response.parsed_body.dig("current_user", "id")).to eq(master.id)
    end

    it "denies the exchange when a custom provider cannot freshly authenticate browser sessions" do
      SiteSetting.allow_anonymous_mode = true
      master = sign_in(Fabricate(:user, trust_level: TrustLevel[1]))
      legacy_provider =
        Class.new(TestCurrentUserProvider) { undef_method :authenticated_session_user }
      Discourse.stubs(:current_user_provider).returns(legacy_provider)

      expect { post "/u/toggle-anon.json" }.not_to change { UserAuthToken.count }
      expect(response.status).to eq(403)
      get "/session/current.json"
      expect(response.parsed_body.dig("current_user", "id")).to eq(master.id)
    end

    it "denies a shadow user API key even when accompanied by a valid shadow cookie" do
      SiteSetting.allow_anonymous_mode = true
      master = sign_in(Fabricate(:user, trust_level: TrustLevel[1]))
      post "/u/toggle-anon.json"
      expect(response.status).to eq(200)

      key =
        Fabricate(
          :user_api_key,
          user: master.shadow_user,
          scopes: [Fabricate.build(:user_api_key_scope, name: "write")],
        )
      key_headers = { HTTP_USER_API_KEY: key.key }

      expect { post "/u/toggle-anon.json", headers: key_headers }.not_to change {
        UserAuthToken.where(user_id: master.id).count
      }
      expect(response.status).to eq(403)

      reset!
      get "/session/current.json", headers: key_headers
      expect(response.parsed_body.dig("current_user", "id")).to eq(master.shadow_user.id)

      expect { post "/u/toggle-anon.json", headers: key_headers }.not_to change {
        UserAuthToken.where(user_id: master.id).count
      }
      expect(response.status).to eq(403)
      get "/session/current.json"
      expect(response.status).to eq(404)
    end
  end
end
