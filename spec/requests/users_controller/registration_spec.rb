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

  describe "#create" do
    def honeypot_magic(params)
      get "/session/hp.json"
      json = response.parsed_body
      params[:password_confirmation] = json["value"]
      params[:challenge] = json["challenge"].reverse
      params
    end

    before do
      UsersController.any_instance.stubs(:honeypot_value).returns(nil)
      UsersController.any_instance.stubs(:challenge_value).returns(nil)
      SiteSetting.allow_new_registrations = true
      @user = Fabricate.build(:user, email: "foobar@example.com", password: "strongpassword")
    end

    let(:post_user_params) do
      { name: @user.name, username: @user.username, password: "strongpassword", email: @user.email }
    end

    def post_user(extra_params = {})
      post "/u.json", params: post_user_params.merge(extra_params)
    end

    it "does not log in the registrant when the email owner activates the account before signup finishes" do
      activated = false
      allow_any_instance_of(User).to receive(:save).and_wrap_original do |save, *args|
        saved = save.call(*args)
        if saved && !activated && (created_user = User.find_by_email(post_user_params[:email]))
          activated = true
          token =
            Fabricate(:email_token, user: created_user, scope: EmailToken.scopes[:email_login])
          EmailToken.confirm(
            token.token,
            scope: EmailToken.scopes[:email_login],
            invalidate_unverified_password: true,
          )
        end
        saved
      end

      post_user

      expect(response.parsed_body["success"]).to eq(false)
      expect(session[:current_user_id]).to be_nil
      expect(User.find_by_email(post_user_params[:email])).to be_active
    end

    it "rejects signup from a logged-in browser session" do
      sign_in(user1)

      expect { post_user }.not_to change { User.count }

      expect(response.status).to eq(403)
    end

    it "returns 400 when username is not a string" do
      expect { post_user(username: ["a" * 500]) }.not_to change { User.count }

      expect(response.status).to eq(400)
    end

    it "rejects signup from an admin browser session" do
      sign_in(admin)

      expect { post_user }.not_to change { User.count }

      expect(response.status).to eq(403)
    end

    it "allows signup with an API key" do
      api_key = Fabricate(:api_key, user: user1)

      expect do
        post "/u.json", params: post_user_params, headers: { HTTP_API_KEY: api_key.key }
      end.to change { User.count }.by(1)

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
    end

    it "accepts only signup fields from anonymous registration" do
      visible_field = Fabricate(:user_field, show_on_signup: true, editable: false)
      hidden_field = Fabricate(:user_field, show_on_signup: false, editable: false)

      post_user(
        user_fields: {
          visible_field.id.to_s => "visible",
          hidden_field.id.to_s => "hidden",
        },
      )

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      created_user = User.find(response.parsed_body["user_id"])
      expect(created_user.user_fields).to eq(
        visible_field.id.to_s => "visible",
        hidden_field.id.to_s => nil,
      )
    end

    it "skips hidden required fields during anonymous registration" do
      Fabricate(:user_field, show_on_signup: false, requirement: "on_signup")

      post_user

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
    end

    it "accepts only signup fields from a regular user API key" do
      hidden_field = Fabricate(:user_field, show_on_signup: false, editable: true)
      api_key = Fabricate(:api_key, user: user1)

      post "/u.json",
           params: post_user_params.merge(user_fields: { hidden_field.id.to_s => "hidden" }),
           headers: {
             HTTP_API_KEY: api_key.key,
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      created_user = User.find(response.parsed_body["user_id"])
      expect(created_user.user_fields).to eq(hidden_field.id.to_s => nil)
    end

    it "accepts hidden fields from an administrator API key" do
      hidden_field = Fabricate(:user_field, show_on_signup: false, editable: false)
      api_key = Fabricate(:api_key, user: admin)

      post "/u.json",
           params: post_user_params.merge(user_fields: { hidden_field.id.to_s => "provisioned" }),
           headers: {
             HTTP_API_KEY: api_key.key,
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      created_user = User.find(response.parsed_body["user_id"])
      expect(created_user.user_fields).to eq(hidden_field.id.to_s => "provisioned")
    end

    context "when email params is missing" do
      it "returns the missing-email error" do
        post "/u.json",
             params: {
               name: @user.name,
               username: @user.username,
               password: "testing12352343",
             }
        expect(response.status).to eq(400)
      end
    end

    context "when using an encoded email that decodes to an invalid email" do
      it "blocks the registration" do
        post_user(email: "=?x?q?hacker=40hackerdomain.com=3e=00?=osama@discourseemail.com")
        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(false)
        expect(response.parsed_body["message"]).to eq("Primary email is invalid.")
        expect(response.parsed_body["user_id"]).to be_blank
      end
    end

    context "when using an encoded email that decodes to a valid email" do
      # + An 'encoded-word' MUST NOT appear in any portion of an 'addr-spec'.
      #
      # https://datatracker.ietf.org/doc/html/rfc2047
      it "blocks the registration" do
        post_user(
          email:
            "=?utf-8?q?=6f=73=61=6d=61=2d=69=6e=2d=71=2d=65=6e=63=6f=64=69=6e=67?=@discourse.org",
        )
        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(false)
        expect(response.parsed_body["message"]).to eq("Primary email is invalid.")
        expect(response.parsed_body["user_id"]).to be_blank
      end
    end

    context "when creating a user" do
      it "rejects a new user language outside the allowed list" do
        SiteSetting.allowed_user_locales = "fr|ja"

        post_user(locale: "de")

        expect(response.parsed_body["success"]).to eq(false)
        expect(response.parsed_body["errors"]["locale"]).to be_present
        expect(User.where(username: @user.username)).not_to exist
      end

      it "sets the user locale to I18n.locale" do
        SiteSetting.default_locale = "en"
        I18n.stubs(:locale).returns(:fr)
        post_user
        expect(User.find_by(username: @user.username).locale).to eq("fr")
      end

      it "requires invite code when specified" do
        expect(SiteSetting.require_invite_code).to eq(false)
        SiteSetting.invite_code = "abc def"
        expect(SiteSetting.require_invite_code).to eq(true)

        post_user(invite_code: "abcd")
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["success"]).to eq(false)

        # case insensitive and stripped of leading/ending spaces
        post_user(invite_code: " AbC deF ")
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["success"]).to eq(true)
      end

      context "when timezone is provided as a guess on signup" do
        it "sets the timezone" do
          post_user(timezone: "Australia/Brisbane")
          expect(response.status).to eq(200)
          expect(User.find_by(username: @user.username).user_option.timezone).to eq(
            "Australia/Brisbane",
          )
        end
      end

      context "when signup params include protected profile attributes" do
        fab!(:whisperers_group, :group)

        let(:created_user) { User.find(response.parsed_body["user_id"]) }

        before { SiteSetting.whispers_allowed_groups = whisperers_group.id.to_s }

        it "ignores protected profile attributes on unauthenticated signup" do
          post_user(
            title: "Moderator",
            primary_group_id: whisperers_group.id,
            flair_group_id: whisperers_group.id,
          )

          expect(response).to have_http_status(:ok)
          expect(created_user).to have_attributes(
            title: nil,
            primary_group_id: nil,
            flair_group_id: nil,
          )
          expect(created_user).not_to be_a_whisperer
        end
      end

      context "with discourse connect enabled" do
        before do
          SiteSetting.discourse_connect_url = "http://example.com/sso"
          SiteSetting.discourse_connect_secret = "x" * 10
          SiteSetting.enable_discourse_connect = true
        end

        it "blocks registration for local logins" do
          SiteSetting.enable_local_logins = true
          post_user

          response_body = response.parsed_body
          expect(response_body["message"]).to eq(
            "New account registrations are only allowed through Discourse Connect.",
          )
        end
      end

      context "with local logins disabled" do
        before do
          SiteSetting.enable_local_logins = false
          enable_auth_provider(:google_oauth2)
        end

        it "blocks registration without authenticator information" do
          post_user
          expect(response.status).to eq(403)
        end

        it "blocks with a regular api key" do
          api_key = Fabricate(:api_key, user: user1)
          post "/u.json", params: post_user_params, headers: { HTTP_API_KEY: api_key.key }
          expect(response.status).to eq(403)
        end

        it "works with an admin api key" do
          api_key = Fabricate(:api_key, user: admin)
          post "/u.json", params: post_user_params, headers: { HTTP_API_KEY: api_key.key }
          expect(response.status).to eq(200)
        end
      end

      context "with external_ids" do
        fab!(:api_key, refind: false) { Fabricate(:api_key, user: admin) }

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
          # Tell UserAuthenticator our user authenticated previously.
          allow(UserAuthenticator).to receive(:new).and_wrap_original do |original_method, user|
            authenticated_session = { authentication: { email: "foo" } }
            original_method.call(user, authenticated_session)
          end
        end

        after { DiscoursePluginRegistry.reset! }

        it "creates User record" do
          params = {
            username: "foobar",
            email: "test@example.com",
            external_ids: {
              "pluginauth" => "pluginauth_uid",
            },
          }

          expect {
            post "/u.json", params: params, headers: { HTTP_API_KEY: api_key.key }
          }.to change { UserAssociatedAccount.count }.by(1).and change { User.count }.by(1)

          expect(response.status).to eq(200)

          user = User.last
          user_associated_account = UserAssociatedAccount.last

          expect(user.username).to eq("foobar")
          expect(user.email).to eq("test@example.com")
          expect(user.user_associated_account_ids).to contain_exactly(user_associated_account.id)
          expect(user_associated_account.provider_name).to eq("pluginauth")
          expect(user_associated_account.provider_uid).to eq("pluginauth_uid")
          expect(user_associated_account.user_id).to eq(user.id)
        end

        it "returns error if external ID provider does not exist" do
          params = {
            username: "foobar",
            email: "test@example.com",
            external_ids: {
              "pluginauth2" => "pluginauth_uid",
            },
          }

          post "/u.json", params: params, headers: { HTTP_API_KEY: api_key.key }
          expect(response.status).to eq(400)
        end

        it "cannot set external_ids with a granular users:create API key" do
          staged = Fabricate(:staged, email: "test@example.com", active: true)
          granular_api_key =
            Fabricate(
              :api_key,
              user: admin,
              api_key_scopes: [
                Fabricate.build(:api_key_scope, resource: "users", action: "create"),
              ],
            )

          params = {
            username: "foobar",
            email: "test@example.com",
            external_ids: {
              "pluginauth" => "pluginauth_uid",
            },
          }

          expect {
            post "/u.json", params: params, headers: { HTTP_API_KEY: granular_api_key.key }
          }.not_to change { UserAssociatedAccount.count }

          expect(response.status).to eq(403)
          expect(staged.reload).to have_attributes(staged: true, active: true)
          expect(staged.custom_fields["from_staged"]).to be_nil
        end
      end
    end

    context "when creating a non active user (unconfirmed email)" do
      it "returns 403 forbidden when local logins are disabled" do
        SiteSetting.enable_local_logins = false
        post_user

        expect(response.status).to eq(403)
      end

      it "returns an error when new registrations are disabled" do
        SiteSetting.allow_new_registrations = false

        post_user
        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["success"]).to eq(false)
        expect(json["message"]).to be_present
      end

      it "creates a user correctly" do
        post_user
        expect(response.status).to eq(200)
        expect(response.parsed_body["active"]).to be_falsey

        # should save user_created_message in server session
        expect(server_session["user_created_message"]).to be_present
        expect(session[SessionController::ACTIVATE_USER_KEY]).to be_present

        expect(Jobs::SendSystemMessage.jobs.size).to eq(0)

        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
        args = Jobs::CriticalUserEmail.jobs.first["args"].first
        expect(args["type"]).to eq("signup")
      end

      context "when `must approve users` site setting is enabled" do
        before { SiteSetting.must_approve_users = true }

        it "creates a user correctly" do
          post_user
          expect(response.status).to eq(200)

          expect(response.parsed_body["active"]).to be_falsey

          # should save user_created_message in server session
          expect(server_session["user_created_message"]).to be_present
          expect(session[SessionController::ACTIVATE_USER_KEY]).to be_present

          expect(Jobs::SendSystemMessage.jobs.size).to eq(0)

          expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
          args = Jobs::CriticalUserEmail.jobs.first["args"].first
          expect(args["type"]).to eq("signup")
        end
      end

      context "when normalize_emails is enabled" do
        let(:email) { "jane+100@gmail.com" }
        let(:dupe_email) { "jane+191@gmail.com" }
        let!(:user) { Fabricate(:user, email: email, password: "strongpassword") }

        before do
          SiteSetting.hide_email_address_taken = true
          SiteSetting.normalize_emails = true
        end

        it "sends an email to normalized email owner when hide_email_address_taken is enabled" do
          expect do
            expect_enqueued_with(
              job: Jobs::CriticalUserEmail,
              args: {
                type: "account_exists",
                user_id: user.id,
              },
            ) do
              post "/u.json",
                   params: {
                     name: "Jane Doe",
                     username: "janedoe9999",
                     password: "strongpassword",
                     email: dupe_email,
                   }
            end
          end.to_not change { User.count }

          expect(response.status).to eq(200)
          expect(server_session["user_created_message"]).to be_present
        end

        it "returns an activation email message without stale controls on OAuth signup when hide_email_address_taken is enabled" do
          SiteSetting.google_oauth2_client_id = "client-id"
          SiteSetting.google_oauth2_client_secret = "client-secret"
          SiteSetting.enable_google_oauth2_logins = true

          post "/u.json",
               params: {
                 name: "Prior User",
                 username: "prioruser",
                 password: "strongpassword",
                 email: "prior@example.com",
               }
          expect(session[SessionController::ACTIVATE_USER_KEY]).to be_present

          server_session[:authentication] = {
            email: dupe_email,
            email_valid: true,
            authenticator_name: "google_oauth2",
          }

          expect do
            expect_enqueued_with(
              job: Jobs::CriticalUserEmail,
              args: {
                type: "account_exists",
                user_id: user.id,
              },
            ) do
              post "/u.json",
                   params: {
                     name: "Jane Doe",
                     username: "janedoe9999",
                     email: dupe_email,
                   }
            end
          end.to_not change { User.count }

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["success"]).to eq(true)
          expect(json["active"]).to eq(false)
          expect(json["message"]).to eq(I18n.t("login.activate_email", email: dupe_email))
          expect(server_session["user_created_message"]).to eq(
            I18n.t("login.activate_email", email: dupe_email),
          )
          expect(session[SessionController::ACTIVATE_USER_KEY]).to be_nil
          expect(server_session[:authentication]).to be_nil

          get "/u/account-created"
          expect(response.status).to eq(200)
          expect(response.body).to have_tag("script#data-preloaded") do |element|
            preloaded = JSON.parse(element.current_scope.text)
            account_created = JSON.parse(preloaded["accountCreated"])
            expect(account_created["message"]).to eq(
              I18n.t("login.activate_email", email: dupe_email),
            )
            expect(account_created["show_controls"]).to eq(false)
            expect(account_created).not_to have_key("username")
            expect(account_created).not_to have_key("email")
          end
        end

        it "returns an approval message on OAuth signup when must_approve_users and hide_email_address_taken are enabled" do
          SiteSetting.must_approve_users = true
          SiteSetting.google_oauth2_client_id = "client-id"
          SiteSetting.google_oauth2_client_secret = "client-secret"
          SiteSetting.enable_google_oauth2_logins = true

          server_session[:authentication] = {
            email: dupe_email,
            email_valid: true,
            authenticator_name: "google_oauth2",
          }

          expect do
            expect_enqueued_with(
              job: Jobs::CriticalUserEmail,
              args: {
                type: "account_exists",
                user_id: user.id,
              },
            ) do
              post "/u.json",
                   params: {
                     name: "Jane Doe",
                     username: "janedoe9999",
                     email: dupe_email,
                   }
            end
          end.to_not change { User.count }

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["success"]).to eq(true)
          expect(json["active"]).to eq(false)
          expect(json["message"]).to eq(I18n.t("login.wait_approval"))
          expect(session[SessionController::ACTIVATE_USER_KEY]).to be_nil
          expect(server_session[:authentication]).to be_nil
        end

        it "returns an alias error when hide_email_address_taken is disabled" do
          SiteSetting.hide_email_address_taken = false

          expect do
            post "/u.json",
                 params: {
                   name: "Jane Doe",
                   username: "janedoe9999",
                   password: "strongpassword",
                   email: dupe_email,
                 }
          end.to_not change { User.count }

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["success"]).to eq(false)
          expect(json["message"]).to eq(
            User.new.errors.full_message(:email, I18n.t("user.email.alias_taken")),
          )
          expect(json.dig("errors", "email")).to eq([I18n.t("user.email.alias_taken")])
        end
      end

      context "when users already exists with given email" do
        let!(:existing) { Fabricate(:user, email: post_user_params[:email]) }

        it "returns an error if hide_email_address_taken is disabled" do
          SiteSetting.hide_email_address_taken = false

          post_user
          expect(response.status).to eq(200)

          json = response.parsed_body
          expect(json["success"]).to eq(false)
          expect(json["message"]).to be_present
        end

        it "returns success if hide_email_address_taken is enabled" do
          SiteSetting.hide_email_address_taken = true
          expect {
            expect_enqueued_with(
              job: Jobs::CriticalUserEmail,
              args: {
                type: "account_exists",
                user_id: existing.id,
              },
            ) { post_user }
          }.to_not change { User.count }

          expect(response.status).to eq(200)
          expect(server_session["user_created_message"]).to be_present

          json = response.parsed_body
          expect(json["active"]).to be_falsey
          expect(json["message"]).to eq(
            I18n.t("login.activate_email", email: post_user_params[:email]),
          )
          expect(json["user_id"]).not_to be_present

          existing.destroy!
          expect { post_user }.to change { User.count }
          expect(response.status).to eq(200)
          json = response.parsed_body

          expect(json["active"]).to be_falsey
          expect(json["message"]).to eq(
            I18n.t("login.activate_email", email: post_user_params[:email]),
          )
          expect(json["user_id"]).not_to be_present
        end

        it "does not disclose the existing account when the form is otherwise invalid" do
          SiteSetting.hide_email_address_taken = true

          post_user(password: "short")
          taken = response.parsed_body

          post_user(password: "short", email: "fresh@example.com")
          free = response.parsed_body

          expect(taken["success"]).to eq(false)
          expect(taken.slice("message", "errors")).to eq(free.slice("message", "errors"))
        end
      end
    end

    context "when creating as active" do
      it "does not create the user as active" do
        post "/u.json", params: post_user_params.merge(active: true)
        expect(response.status).to eq(200)
        expect(response.parsed_body["active"]).to be_falsey
      end

      context "with a regular api key" do
        fab!(:api_key, refind: false) { Fabricate(:api_key, user: user1) }

        it "does not activate the user with a regular API key" do
          post "/u.json",
               params: post_user_params.merge(active: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["active"]).to be_falsey
        end
      end

      context "with an admin api key" do
        fab!(:api_key, refind: false) { Fabricate(:api_key, user: admin) }

        it "creates the user as active with an admin key" do
          SiteSetting.send_welcome_message = true
          SiteSetting.must_approve_users = true

          # Sidekiq::Client.expects(:enqueue).never
          post "/u.json",
               params: post_user_params.merge(approved: true, active: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }

          expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
          expect(Jobs::SendSystemMessage.jobs.size).to eq(0)

          expect(response.status).to eq(200)
          expect(response.parsed_body["active"]).to be_truthy
          new_user = User.find(response.parsed_body["user_id"])
          expect(new_user.active).to eq(true)
          expect(new_user.approved).to eq(true)
          expect(new_user.approved_by_id).to eq(admin.id)
          expect(new_user.approved_at).to_not eq(nil)
          expect(new_user.email_tokens.where(confirmed: true, email: new_user.email)).to exist
        end

        it "creates a reviewable for an active unapproved user" do
          Jobs.run_immediately!
          SiteSetting.must_approve_users = true

          post "/u.json",
               params: post_user_params.merge(active: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }

          expect(response.status).to eq(200)
          json = response.parsed_body

          new_user = User.find(json["user_id"])
          expect(json["active"]).to be_truthy
          expect(new_user.approved).to eq(false)
          expect(ReviewableUser.pending.find_by(target: new_user)).to be_present
        end

        it "does not create a reviewable for an inactive user" do
          Jobs.run_immediately!
          SiteSetting.must_approve_users = true

          post "/u.json", params: post_user_params, headers: { HTTP_API_KEY: api_key.key }

          expect(response.status).to eq(200)
          json = response.parsed_body

          new_user = User.find(json["user_id"])
          expect(json["active"]).to eq(false)
          expect(new_user.approved).to eq(false)
          expect(ReviewableUser.pending.find_by(target: new_user)).to be_blank
        end

        it "does not create the developer as active" do
          Rails.configuration.stubs(:developer_emails).returns([post_user_params[:email]])

          post "/u.json",
               params: post_user_params.merge(password: "strongpassword12345", active: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["active"]).to eq(false)
          expect(User.find_by_email(post_user_params[:email]).active).to eq(false)
        end

        it "does not activate a developer email with different case" do
          Rails.configuration.stubs(:developer_emails).returns(["foobar@example.com"])

          post "/u.json",
               params:
                 post_user_params.merge(
                   email: "Foobar@example.com",
                   password: "strongpassword12345",
                   active: true,
                 ),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["active"]).to eq(false)
          new_user = User.find_by_email("foobar@example.com")
          expect(new_user.active).to eq(false)
          expect(new_user.admin).to eq(false)
        end

        it "does not activate a developer email with surrounding whitespace" do
          Rails.configuration.stubs(:developer_emails).returns(["foobar@example.com"])

          post "/u.json",
               params:
                 post_user_params.merge(
                   email: " Foobar@example.com ",
                   password: "strongpassword12345",
                   active: true,
                 ),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["active"]).to eq(false)
          new_user = User.find_by_email("foobar@example.com")
          expect(new_user.active).to eq(false)
          expect(new_user.admin).to eq(false)
        end

        it "does not copy the administrator's locale to the new user" do
          SiteSetting.allowed_user_locales = "all"
          admin.update!(locale: :fr)

          post "/u.json",
               params: post_user_params.merge(active: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }
          expect(response.status).to eq(200)

          json = response.parsed_body
          new_user = User.find(json["user_id"])
          expect(new_user.locale).not_to eq("fr")
        end

        it "automatically approves a user from a configured email domain" do
          Jobs.run_immediately!
          SiteSetting.must_approve_users = true
          SiteSetting.auto_approve_email_domains = "example.com"

          post "/u.json",
               params: post_user_params.merge(active: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }

          expect(response.status).to eq(200)
          json = response.parsed_body

          new_user = User.find(json["user_id"])
          expect(json["active"]).to be_truthy
          expect(new_user.approved).to be_truthy
          expect(ReviewableUser.pending.find_by(target: new_user)).to be_blank
        end
      end
    end

    context "when creating as staged" do
      it "does not create the user as staged" do
        post "/u.json", params: post_user_params.merge(staged: true)
        expect(response.status).to eq(200)
        new_user = User.where(username: post_user_params[:username]).first
        expect(new_user.staged?).to eq(false)
      end

      context "with a regular api key" do
        fab!(:api_key, refind: false) { Fabricate(:api_key, user: user1) }

        it "does not stage the user with a regular API key" do
          post "/u.json",
               params: post_user_params.merge(staged: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }
          expect(response.status).to eq(200)

          new_user = User.where(username: post_user_params[:username]).first
          expect(new_user.staged?).to eq(false)
        end
      end

      context "with an admin api key" do
        fab!(:user) { admin }
        fab!(:api_key, refind: false) { Fabricate(:api_key, user: user) }

        it "creates the user as staged with a regular key" do
          post "/u.json",
               params: post_user_params.merge(staged: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }
          expect(response.status).to eq(200)

          new_user = User.where(username: post_user_params[:username]).first
          expect(new_user.staged?).to eq(true)
        end

        it "does not create the developer as staged" do
          UsernameCheckerService.expects(:is_developer?).returns(true)
          post "/u.json",
               params: post_user_params.merge(staged: true),
               headers: {
                 HTTP_API_KEY: api_key.key,
               }
          expect(response.status).to eq(200)

          new_user = User.where(username: post_user_params[:username]).first
          expect(new_user.staged?).to eq(false)
        end
      end
    end

    context "when creating an active user (confirmed email)" do
      before { User.any_instance.stubs(:active?).returns(true) }

      it "enqueues a welcome email" do
        User.any_instance.expects(:enqueue_welcome_message).with("welcome_user")

        post_user
        expect(response.status).to eq(200)

        # should save user_created_message in server session
        expect(server_session["user_created_message"]).to be_present
        expect(session[SessionController::ACTIVATE_USER_KEY]).to be_present
      end

      it "shows the 'active' message" do
        User.any_instance.expects(:enqueue_welcome_message)
        post_user
        expect(response.status).to eq(200)
        expect(response.parsed_body["message"]).to eq(I18n.t "login.active")
      end

      it "logs in the new user" do
        User.any_instance.expects(:enqueue_welcome_message)
        post_user
        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to be_present
      end

      it "indicates the user is active in the response" do
        User.any_instance.expects(:enqueue_welcome_message)
        post_user
        expect(response.status).to eq(200)
        expect(response.parsed_body["active"]).to be_truthy
      end

      it 'doesn\'t succeed when new registrations are disabled' do
        SiteSetting.allow_new_registrations = false

        post_user
        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["success"]).to eq(false)
        expect(json["message"]).to be_present
      end

      context "with authentication records for" do
        before do
          OmniAuth.config.test_mode = true

          OmniAuth.config.mock_auth[:twitter] = OmniAuth::AuthHash.new(
            provider: "twitter",
            uid: "123545",
            info:
              OmniAuth::AuthHash::InfoHash.new(
                email: "osama@mail.com",
                nickname: "testosama",
                name: "Osama Test",
              ),
          )

          Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:twitter]
          enable_auth_provider(:twitter)
          get "/auth/twitter/callback.json"
        end

        after do
          Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:twitter] = nil
          OmniAuth.config.test_mode = false
        end

        it "creates Twitter user information when required" do
          post "/u.json",
               params: {
                 name: "Test Osama",
                 username: "testosama",
                 password: "strongpassword",
                 email: "osama@mail.com",
               }

          expect(response.status).to eq(200)
          expect(UserAssociatedAccount.where(provider_name: "twitter").count).to eq(1)
        end

        it "returns an error when email has been changed from the validated email address" do
          post "/u.json",
               params: {
                 name: "Test Osama",
                 username: "testosama",
                 password: "strongpassword",
                 email: "unvalidatedemail@mail.com",
               }

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["success"]).to eq(false)
          expect(json["message"]).to be_present
        end

        it "creates the user when email validation is required" do
          post "/u.json",
               params: {
                 name: "Test Osama",
                 username: "testosama",
                 password: "strongpassword",
                 email: "osama@mail.com",
               }

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["success"]).to eq(true)
        end
      end

      context "with no email in the auth payload" do
        before do
          OmniAuth.config.test_mode = true
          OmniAuth.config.mock_auth[:twitter] = OmniAuth::AuthHash.new(
            provider: "twitter",
            uid: "123545",
            info: OmniAuth::AuthHash::InfoHash.new(nickname: "testosama", name: "Osama Test"),
          )
          Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:twitter]
          enable_auth_provider(:twitter)
          get "/auth/twitter/callback.json"
        end

        after do
          Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:twitter] = nil
          OmniAuth.config.test_mode = false
        end

        it "creates the user" do
          Rails.application.env_config["omniauth.auth"].info.email = nil

          post "/u.json",
               params: {
                 name: "Test Osama",
                 username: "testosama",
                 password: "strongpassword",
                 email: "osama@mail.com",
               }

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["success"]).to eq(true)
        end
      end
    end

    context "when external signup overrides profile fields" do
      include OmniauthHelpers

      before do
        SiteSetting.auth_overrides_username = true
        SiteSetting.auth_overrides_name = true
        enable_auth_provider(:google_oauth2)
        OmniAuth.config.test_mode = true
      end

      after { reset_omniauth_config(:google_oauth2) }

      shared_examples "provider profile overrides" do |email, verified|
        it "uses the provider profile and only activates verified email" do
          mock_google_auth(email: email, name: "Provider 猫", verified: verified)
          OmniAuth.config.mock_auth[:google_oauth2].info.nickname = "providerusername"
          get "/auth/google_oauth2/callback"

          post_user(username: "visitorusername", name: "Visitor name")

          expect(response.status).to eq(200)
          expect(response.parsed_body).to include("success" => true, "active" => verified)
          expect(User.find_by_email(post_user_params[:email])).to have_attributes(
            username: "providerusername",
            name: "Provider 猫",
          )
        end
      end

      context "with unverified email" do
        before { Fabricate(:staged, email: post_user_params[:email]) }

        include_examples "provider profile overrides", "provider@example.com", false
      end

      context "with missing email" do
        include_examples "provider profile overrides", nil, false
      end

      context "with verified email" do
        include_examples "provider profile overrides", "foobar@example.com", true
      end

      it "does not rename a staged user when the verified provider email does not match" do
        staged_user = Fabricate(:staged, email: post_user_params[:email])
        original_profile = staged_user.attributes.slice("username", "name")
        mock_google_auth(email: "provider@example.com", name: "Provider 猫")
        OmniAuth.config.mock_auth[:google_oauth2].info.nickname = "providerusername"
        get "/auth/google_oauth2/callback"

        post_user(username: "visitorusername", name: "Visitor name")

        expect(response.parsed_body).to include(
          "success" => false,
          "message" => I18n.t("login.incorrect_username_email_or_password"),
        )
        expect(staged_user.reload.attributes.slice("username", "name")).to eq(original_profile)
      end
    end

    it "creates user successfully but doesn't activate the account" do
      post_user
      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["success"]).to eq(true)
      expect(User.find_by(username: @user.username).active).to eq(false)
    end

    shared_examples "honeypot fails" do
      it "does not create a new user" do
        User.any_instance.expects(:enqueue_welcome_message).never

        expect { post "/u.json", params: create_params }.to_not change { User.count }

        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["success"]).to eq(true)

        # should not change the session
        expect(server_session["user_created_message"]).to be_blank
        expect(session[SessionController::ACTIVATE_USER_KEY]).to be_blank
      end
    end

    context "when honeypot value is wrong" do
      before { UsersController.any_instance.stubs(:honeypot_value).returns("abc") }

      let(:create_params) do
        {
          name: @user.name,
          username: @user.username,
          password: "strongpassword",
          email: @user.email,
          password_confirmation: "wrong",
        }
      end

      include_examples "honeypot fails"
    end

    context "when challenge answer is wrong" do
      before { UsersController.any_instance.stubs(:challenge_value).returns("abc") }

      let(:create_params) do
        {
          name: @user.name,
          username: @user.username,
          password: "strongpassword",
          email: @user.email,
          challenge: "abc",
        }
      end

      include_examples "honeypot fails"
    end

    context "when 'invite only' setting is enabled" do
      before { SiteSetting.invite_only = true }

      let(:create_params) do
        {
          name: @user.name,
          username: @user.username,
          password: "strongpassword",
          email: @user.email,
        }
      end

      include_examples "honeypot fails"
    end

    shared_examples "failed signup" do
      it "does not create a new user" do
        expect { post "/u.json", params: create_params }.to_not change { User.count }
        expect(response.status).to eq(200)
      end

      it "reports the failed signup" do
        post "/u.json", params: create_params
        json = response.parsed_body
        expect(json["success"]).not_to eq(true)

        # should not change the session
        expect(server_session["user_created_message"]).to be_blank
        expect(session[SessionController::ACTIVATE_USER_KEY]).to be_blank
      end
    end

    context "when password is blank" do
      let(:create_params) do
        { name: @user.name, username: @user.username, password: "", email: @user.email }
      end

      include_examples "failed signup"
    end

    context "when password is too long" do
      let(:create_params) do
        {
          name: @user.name,
          username: @user.username,
          password: "x" * (User.max_password_length + 1),
          email: @user.email,
        }
      end

      include_examples "failed signup"
    end

    context "when username is too long" do
      let(:oversized_username) { "a" * 50_000 }

      it "rejects signup without reflecting the username", :aggregate_failures do
        expect { post_user(username: oversized_username) }.not_to change { User.count }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(false)
        expect(response.body.bytesize).to be < 1_000
        expect(response.body).not_to include(oversized_username)
      end
    end

    context "when password param is missing" do
      let(:create_params) { { name: @user.name, username: @user.username, email: @user.email } }

      include_examples "failed signup"
    end

    context "with a reserved username" do
      let(:create_params) do
        { name: @user.name, username: "Reserved", email: @user.email, password: "strongpassword" }
      end

      before { SiteSetting.reserved_usernames = "a|reserved|b" }

      include_examples "failed signup"
    end

    context "with a username that matches a user route" do
      let(:create_params) do
        {
          name: @user.name,
          username: "account-created",
          email: @user.email,
          password: "strongpassword",
        }
      end

      include_examples "failed signup"
    end

    context "with a missing username" do
      let(:create_params) { { name: @user.name, email: @user.email, password: "x" * 20 } }

      it "does not create a new user" do
        expect { post "/u.json", params: create_params }.to_not change { User.count }
        expect(response.status).to eq(400)
      end
    end

    context "when an Exception is raised" do
      before { User.any_instance.stubs(:save).raises(ActiveRecord::StatementInvalid.new("Oh no")) }

      let(:create_params) do
        {
          name: @user.name,
          username: @user.username,
          password: "strongpassword",
          email: @user.email,
        }
      end

      include_examples "failed signup"
    end

    context "when using an unknown value for an enum user field on signup" do
      fab!(:user_field, :user_field_dropdown)

      let(:create_params) do
        {
          name: @user.name,
          username: @user.username,
          password: "strongpassword",
          email: @user.email,
          user_fields: {
            user_field.id.to_s => "Juice",
          },
        }
      end

      include_examples "failed signup"
    end

    context "when using a value that isn't a number for a number user field on signup" do
      fab!(:user_field) { Fabricate(:user_field, field_type: "number") }

      let(:create_params) do
        {
          name: @user.name,
          username: @user.username,
          password: "strongpassword",
          email: @user.email,
          user_fields: {
            user_field.id.to_s => "forty-two",
          },
        }
      end

      include_examples "failed signup"
    end

    context "with custom fields" do
      fab!(:user_field)
      fab!(:another_field, :user_field)
      fab!(:optional_field) { Fabricate(:user_field, requirement: "optional") }

      context "without a value for the fields" do
        let(:create_params) do
          { name: @user.name, password: "watwatwat", username: @user.username, email: @user.email }
        end

        include_examples "failed signup"
      end

      context "with values for the fields" do
        let(:update_user_url) { "/u/#{user1.username}.json" }
        let(:field_id) { user_field.id.to_s }

        context "with multple select fields" do
          before { sign_in(user1) }

          let(:valid_options) { %w[Axe Sword] }

          fab!(:user_field) do
            Fabricate(:user_field, field_type: "multiselect") do
              user_field_options do
                [
                  Fabricate(:user_field_option, value: "Axe"),
                  Fabricate(:user_field_option, value: "Sword"),
                ]
              end
            end
          end

          it "accepts a single value as well as an array" do
            expect do
              put update_user_url, params: { user_fields: { field_id => "Axe" } }
            end.to change { user1.reload.user_fields[field_id] }.from(nil).to("Axe")

            expect do
              put update_user_url, params: { user_fields: { field_id => %w[Axe Juice Sword] } }
            end.to change { user1.reload.user_fields[field_id] }.from("Axe").to(%w[Axe Sword])
          end

          it "rejects unregistered field values" do
            expect do
              put update_user_url, params: { user_fields: { field_id => %w[Juice] } }
            end.not_to change { user1.reload.user_fields[field_id] }
          end

          it "filters valid field values" do
            expect do
              put update_user_url, params: { user_fields: { field_id => %w[Axe Juice Sword] } }
            end.to change { user1.reload.user_fields[field_id] }.from(nil).to(valid_options)
          end

          it "allows registered field values" do
            expect do
              put update_user_url, params: { user_fields: { field_id => valid_options } }
            end.to change { user1.reload.user_fields[field_id] }.from(nil).to(valid_options)
          end

          it "value can't be nil or empty if the field is required" do
            put update_user_url, params: { user_fields: { field_id => valid_options } }

            user_field.for_all_users!

            expect do
              put update_user_url, params: { user_fields: { field_id => nil } }
            end.not_to change { user1.reload.user_fields[field_id] }

            expect do
              put update_user_url, params: { user_fields: { field_id => "" } }
            end.not_to change { user1.reload.user_fields[field_id] }
          end

          it "value is required only on sign-up" do
            user_field.on_signup!

            expect do
              put update_user_url, params: { user_fields: { field_id => "" } }
            end.to change { user1.reload.user_fields[field_id] }.from(nil).to("")

            put update_user_url, params: { user_fields: { field_id => valid_options } }

            expect do
              put update_user_url, params: { user_fields: { field_id => "" } }
            end.not_to change { user1.reload.user_fields[field_id] }
          end

          it "value can nil or empty if the field is not required" do
            put update_user_url, params: { user_fields: { field_id => valid_options } }

            user_field.optional!

            expect do
              put update_user_url, params: { user_fields: { field_id => nil } }
            end.to change { user1.reload.user_fields[field_id] }.from(valid_options).to(nil)

            expect do
              put update_user_url, params: { user_fields: { field_id => "" } }
            end.to change { user1.reload.user_fields[field_id] }.from(nil).to("")
          end
        end

        context "with dropdown fields" do
          before { sign_in(user1) }

          let(:valid_options) { ["Black Mesa", "Fox Hound"] }

          fab!(:user_field) do
            Fabricate(:user_field, field_type: "dropdown") do
              user_field_options do
                [
                  Fabricate(:user_field_option, value: "Black Mesa"),
                  Fabricate(:user_field_option, value: "Fox Hound"),
                ]
              end
            end
          end

          it "rejects unregistered field values" do
            expect do
              put update_user_url, params: { user_fields: { field_id => "Umbrella Corporation" } }
            end.not_to change { user1.reload.user_fields[field_id] }
          end

          it "allows registered field values" do
            expect do
              put update_user_url, params: { user_fields: { field_id => valid_options.first } }
            end.to change { user1.reload.user_fields[field_id] }.from(nil).to(valid_options.first)
          end

          it "value can't be nil if the field is required" do
            put update_user_url, params: { user_fields: { field_id => valid_options.first } }

            user_field.for_all_users!

            expect do
              put update_user_url, params: { user_fields: { field_id => nil } }
            end.not_to change { user1.reload.user_fields[field_id] }
          end

          it "value can be set to nil if the field is not required" do
            put update_user_url, params: { user_fields: { field_id => valid_options.last } }

            user_field.optional!

            expect do
              put update_user_url, params: { user_fields: { field_id => nil } }
            end.to change { user1.reload.user_fields[field_id] }.from(valid_options.last).to(nil)
          end
        end

        context "with number fields" do
          before { sign_in(user1) }

          fab!(:user_field) do
            Fabricate(:user_field, field_type: "number", requirement: "optional")
          end

          def stored_value
            user1.reload.custom_fields["#{User::USER_FIELD_PREFIX}#{field_id}"]
          end

          it "stores numbers in the format a number input submits" do
            %w[42 -7 3.14 .5 1e3 -2.5E-4].each do |number|
              put update_user_url, params: { user_fields: { field_id => " #{number} " } }

              expect(stored_value).to eq(number)
            end
          end

          it "stores numbers sent as JSON numbers" do
            put update_user_url, params: { user_fields: { field_id => 42 } }, as: :json

            expect(response.status).to eq(200)
            expect(stored_value).to eq("42")
          end

          it "discards values that aren't numbers" do
            ["abc", "0x1A", "1_000", "1.", "NaN", "Infinity", "1e999", %w[1 2]].each do |value|
              put update_user_url, params: { user_fields: { field_id => "42" } }
              put update_user_url, params: { user_fields: { field_id => value } }

              expect(stored_value).to be_nil
            end
          end

          it "rejects a value that isn't a number if the field is required" do
            put update_user_url, params: { user_fields: { field_id => "42" } }
            user_field.for_all_users!

            expect do
              put update_user_url, params: { user_fields: { field_id => "abc" } }
            end.not_to change { user1.reload.user_fields[field_id] }

            expect(response.status).to eq(422)
          end
        end

        let(:create_params) do
          {
            name: @user.name,
            password: "suChS3cuRi7y",
            username: @user.username,
            email: @user.email,
            user_fields: {
              user_field.id.to_s => "value1",
              another_field.id.to_s => "value2",
            },
          }
        end

        it "creates the user without the optional field" do
          post "/u.json", params: create_params
          expect(response.status).to eq(200)
          inserted = User.find_by_email(@user.email)
          expect(inserted).to be_present
          expect(inserted.custom_fields).to be_present
          expect(inserted.custom_fields["user_field_#{user_field.id}"]).to eq("value1")
          expect(inserted.custom_fields["user_field_#{another_field.id}"]).to eq("value2")
          expect(inserted.custom_fields["user_field_#{optional_field.id}"]).to be_blank
        end

        it "creates the user with the optional field" do
          create_params[:user_fields][optional_field.id.to_s] = "value3"
          post "/u.json", params: create_params.merge(create_params)
          expect(response.status).to eq(200)
          inserted = User.find_by_email(@user.email)
          expect(inserted).to be_present
          expect(inserted.custom_fields).to be_present
          expect(inserted.custom_fields["user_field_#{user_field.id}"]).to eq("value1")
          expect(inserted.custom_fields["user_field_#{another_field.id}"]).to eq("value2")
          expect(inserted.custom_fields["user_field_#{optional_field.id}"]).to eq("value3")
        end

        it "trims excessively long fields" do
          create_params[:user_fields][optional_field.id.to_s] = ("x" * 3000)
          post "/u.json", params: create_params.merge(create_params)
          expect(response.status).to eq(200)
          inserted = User.find_by_email(@user.email)

          val = inserted.custom_fields["user_field_#{optional_field.id}"]
          expect(val.length).to eq(UserField.max_length)
        end
      end
    end

    context "with only optional custom fields" do
      fab!(:user_field) { Fabricate(:user_field, requirement: "optional") }

      context "without values for the fields" do
        let(:create_params) do
          {
            name: @user.name,
            password: "suChS3cuRi7y",
            username: @user.username,
            email: @user.email,
          }
        end

        it "creates the user without optional field values" do
          post "/u.json", params: create_params
          expect(response.status).to eq(200)
          inserted = User.find_by_email(@user.email)
          expect(inserted).to be_present
          expect(inserted.custom_fields).not_to be_present
          expect(inserted.custom_fields["user_field_#{user_field.id}"]).to be_blank
        end
      end
    end

    context "when taking over a staged account" do
      before do
        UsersController.any_instance.stubs(:honeypot_value).returns("abc")
        UsersController.any_instance.stubs(:challenge_value).returns("efg")
        SessionController.any_instance.stubs(:honeypot_value).returns("abc")
        SessionController.any_instance.stubs(:challenge_value).returns("efg")
      end

      fab!(:staged) { Fabricate(:staged, email: "staged@account.com", active: true) }

      it "does not set a password after email verification claims the staged account" do
        staged.update!(active: false)
        login_code = EmailLoginCode.generate!(email: staged.email)
        redeemed = false
        allow_any_instance_of(User).to receive(:lock!).and_wrap_original do |lock, *args|
          if !redeemed
            redeemed = true
            result =
              EmailLoginCode::Redeem.call(
                params: {
                  email: staged.email,
                  code: login_code.code,
                  username: "verified_owner",
                },
                ip_address: "127.0.0.1",
              )
            expect(result).to run_successfully
          end
          lock.call(*args)
        end

        post "/u.json",
             params:
               honeypot_magic(email: staged.email, username: "attacker", password: "P4ssw0rd$$")

        expect(response.parsed_body["success"]).to eq(false)
        expect(staged.reload).to be_active
        expect(staged.confirm_password?("P4ssw0rd$$")).to eq(false)
      end

      shared_examples "an excluded staged account" do |setting, domains|
        it "preserves the staged account when excluded by #{setting}" do
          SiteSetting.public_send("#{setting}=", domains)

          post "/u.json",
               params:
                 honeypot_magic(email: staged.email, username: "zogstrip", password: "P4ssw0rd$$")

          expect(staged.reload.staged).to eq(true)
          expect(staged.active).to eq(true)
          expect(staged.custom_fields[User::FROM_STAGED]).to be_nil
          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"].join).to include(I18n.t("user.email.not_allowed"))
        end
      end

      include_examples "an excluded staged account", :allowed_email_domains, "allowed.com"
      include_examples "an excluded staged account", :blocked_email_domains, "account.com"

      it "preserves the staged account when its email is screened" do
        ScreenedEmail.block(staged.email)

        post "/u.json",
             params:
               honeypot_magic(email: staged.email, username: "zogstrip", password: "P4ssw0rd$$")

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].join).to include(I18n.t("user.email.blocked"))
        expect(staged.reload.staged).to eq(true)
      end

      it "honors a provider override for the verified staged email" do
        SiteSetting.blocked_email_domains = "account.com"
        server_session[:authentication] = {
          email: staged.email,
          email_valid: true,
          skip_email_validation: true,
        }

        post "/u.json",
             params:
               honeypot_magic(email: staged.email, username: "zogstrip", password: "P4ssw0rd$$")

        expect(response.parsed_body["success"]).to eq(true)
        expect(staged.reload.staged).to eq(false)
      end

      it "does not apply a provider override verified for a different email" do
        SiteSetting.blocked_email_domains = "account.com"
        server_session[:authentication] = {
          email: "other@account.com",
          email_valid: true,
          skip_email_validation: true,
        }

        post "/u.json",
             params:
               honeypot_magic(email: staged.email, username: "zogstrip", password: "P4ssw0rd$$")

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].join).to include(I18n.t("user.email.not_allowed"))
        expect(staged.reload.staged).to eq(true)
      end

      it "claims the staged account" do
        post "/u.json",
             params:
               honeypot_magic(email: staged.email, username: "zogstrip", password: "P4ssw0rd$$")

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)

        created_user = User.find_by_email(staged.email)
        expect(created_user.staged).to eq(false)
        expect(created_user.active).to eq(false)
        expect(created_user.registration_ip_address).to be_present
        expect(!!created_user.custom_fields["from_staged"]).to eq(true)

        # do not allow emails changes please

        put "/u/update-activation-email.json", params: { email: "bob@bob.com" }

        created_user.reload
        expect(created_user.email).to eq("staged@account.com")
        expect(response.status).to eq(403)
      end

      it "works with custom fields" do
        tennis_field = Fabricate(:user_field, show_on_profile: true, name: "Favorite tennis player")

        post "/u.json",
             params:
               honeypot_magic(
                 email: staged.email,
                 username: "dude",
                 password: "P4ssw0rd$$",
                 user_fields: {
                   tennis_field.id => "Nadal",
                 },
               )

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)

        created_user = User.find_by_email(staged.email)
        expect(created_user.staged).to eq(false)
        expect(created_user.active).to eq(false)
        expect(created_user.registration_ip_address).to be_present
        expect(!!created_user.custom_fields["from_staged"]).to eq(true)

        expect(created_user.custom_fields["user_field_#{tennis_field.id}"]).to eq("Nadal")
      end
    end
  end

  describe "#username" do
    it "raises an error when not logged in" do
      put "/u/somename/preferences/username.json"
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      let(:old_username) { "OrigUsername" }
      let(:new_username) { "#{old_username}1234" }

      fab!(:user) { Fabricate(:user, username: "OrigUsername", refresh_auto_groups: true) }

      before do
        user.username = old_username
        sign_in(user)
      end

      it "raises an error without a new_username param" do
        put "/u/#{user.username}/preferences/username.json", params: { username: user.username }
        expect(response).to be_bad_request
        expect(user.reload.username).to eq(old_username)
      end

      it "returns 400 when new_username is not a string" do
        put "/u/#{user.username}/preferences/username.json", params: { new_username: ["a" * 500] }

        expect(response.status).to eq(400)
        expect(user.reload.username).to eq(old_username)
      end

      it 'raises an error when you don\'t have permission to change the username' do
        Guardian.any_instance.expects(:can_edit_username?).with(user).returns(false)

        put "/u/#{user.username}/preferences/username.json", params: { new_username: new_username }

        expect(response).to be_forbidden
        expect(user.reload.username).to eq(old_username)
      end

      it "raises an error when change_username fails" do
        put "/u/#{user.username}/preferences/username.json", params: { new_username: "@" }

        expect(response).to be_unprocessable

        body = response.parsed_body

        expect(body["errors"].first).to include(
          I18n.t("user.username.short", count: User.username_length.begin),
        )

        expect(user.reload.username).to eq(old_username)
      end

      it "raises an error when new_username exceeds maximum length" do
        put "/u/#{user.username}/preferences/username.json",
            params: {
              new_username: "a" * ((UsernameValidator::MAX_CHARS * 3) + 1),
            }

        expect(response).to be_unprocessable
        expect(response.parsed_body["errors"].first).to include(
          I18n.t("user.username.long", count: SiteSetting.max_username_length),
        )
        expect(user.reload.username).to eq(old_username)
      end

      it "returns the username availability" do
        put "/u/#{user.username}/preferences/username.json", params: { new_username: new_username }

        expect(response).to be_successful
        expect(user.reload.username).to eq(new_username)
      end

      it "raises an error when the username clashes with an existing user route" do
        put "/u/#{user.username}/preferences/username.json",
            params: {
              new_username: "account-created",
            }

        body = response.parsed_body

        expect(body["errors"].first).to include(I18n.t("login.reserved_username"))
      end

      it "raises an error when the username is in the reserved list" do
        SiteSetting.reserved_usernames = "reserved"

        put "/u/#{user.username}/preferences/username.json", params: { new_username: "reserved" }
        expect(response).to be_unprocessable

        expect(response.parsed_body["errors"].first).to include(I18n.t("login.reserved_username"))
      end

      it "allows admins to change a username to one in the reserved list" do
        sign_in(admin)
        SiteSetting.reserved_usernames = "reserved"

        put "/u/#{user.username}/preferences/username.json", params: { new_username: "reserved" }
        expect(response).to be_successful

        expect(response.parsed_body["username"]).to eq("reserved")
      end

      it "does not allow admins to change a username to one in the reserved list if that user already exists" do
        sign_in(admin)
        SiteSetting.reserved_usernames = "reserved"
        Fabricate(:user, username: "reserved")

        put "/u/#{user.username}/preferences/username.json", params: { new_username: "reserved" }
        expect(response).to be_unprocessable

        expect(response.parsed_body["errors"].first).to include("Username must be unique")
      end

      it "rejects the change for an old account" do
        # Older than the change period and >1 post
        user.created_at = Time.now - (SiteSetting.username_change_period + 1).days
        PostCreator.new(
          user,
          title: "This is a test topic",
          raw: "This is a test this is a test",
        ).create

        put "/u/#{user.username}/preferences/username.json", params: { new_username: new_username }

        expect(response).to be_forbidden
        expect(user.reload.username).to eq(old_username)
      end

      it "logs a staff member's username change" do
        acting_user = admin
        sign_in(acting_user)

        put "/u/#{user.username}/preferences/username.json", params: { new_username: new_username }

        expect(response).to be_successful
        expect(
          UserHistory.where(
            action: UserHistory.actions[:change_username],
            target_user_id: user.id,
            acting_user_id: acting_user.id,
          ),
        ).to be_present
        expect(user.reload.username).to eq(new_username)
      end

      it "returns the updated username as JSON" do
        put "/u/#{user.username}/preferences/username.json", params: { new_username: new_username }

        expect(response.parsed_body["username"]).to eq(new_username)
      end

      it "returns an error when authentication overrides usernames" do
        SiteSetting.discourse_connect_url = "http://someurl.com"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true
        SiteSetting.auth_overrides_username = true
        acting_user = admin
        sign_in(acting_user)

        put "/u/#{user.username}/preferences/username.json", params: { new_username: new_username }

        expect(response).to be_unprocessable
        expect(response.parsed_body["errors"].first).to include(
          I18n.t("errors.messages.auth_overrides_username"),
        )
      end
    end
  end

  describe "#check_username" do
    it "does not disclose staged accounts or user IDs to anonymous username checks" do
      SiteSetting.hide_email_address_taken = true
      staged_user = Fabricate(:user, staged: true, email: "staged@example.com")

      get "/u/check_username.json",
          params: {
            username: "availableusername",
            for_user_id: staged_user.id,
          }
      known_user_status = response.status
      known_user_response = response.parsed_body

      get "/u/check_username.json",
          params: {
            username: "availableusername",
            for_user_id: staged_user.id + 1_000_000,
          }
      missing_user_status = response.status
      missing_user_response = response.parsed_body

      get "/u/check_username.json",
          params: {
            username: staged_user.username,
            email: staged_user.email,
          }
      matching_email_status = response.status
      matching_email_response = response.parsed_body

      get "/u/check_username.json",
          params: {
            username: staged_user.username,
            email: "other@example.com",
          }
      nonmatching_email_status = response.status
      nonmatching_email_response = response.parsed_body

      expect(
        [known_user_status, missing_user_status, matching_email_status, nonmatching_email_status],
      ).to eq([200, 200, 200, 200])
      expect(known_user_response).to eq(missing_user_response)
      expect(matching_email_response).to eq(nonmatching_email_response)
      expect(matching_email_response["available"]).to eq(false)
    end

    it "allows anonymous signup to claim a staged account with its matching email when email privacy is disabled" do
      SiteSetting.hide_email_address_taken = false
      staged_user = Fabricate(:user, staged: true, email: "staged@example.com")

      get "/u/check_username.json",
          params: {
            username: staged_user.username,
            email: staged_user.email,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["available"]).to eq(true)
    end

    it "returns a length error when username exceeds MAX_RAW_CHARS" do
      SiteSetting.unicode_usernames = true
      oversized = "a#{"\u0301" * UsernameValidator::MAX_RAW_CHARS}"

      get "/u/check_username.json", params: { username: oversized }

      expect(response.status).to eq(200)
      expect(response.parsed_body["errors"]).to eq(
        [I18n.t(:"user.username.long", count: User.username_length.end)],
      )
    end

    it "returns 400 when username is not a string" do
      get "/u/check_username.json", params: { username: ["alice"] }

      expect(response.status).to eq(400)
    end

    it "ignores an ordinary user's target-user parameter" do
      target_user = Fabricate(:user)
      sign_in(user1)

      get "/u/check_username.json",
          params: {
            username: "availableusername",
            for_user_id: target_user.id,
          }
      existing_target_status = response.status
      existing_target_response = response.parsed_body

      get "/u/check_username.json",
          params: {
            username: "availableusername",
            for_user_id: target_user.id + 1_000_000,
          }
      missing_target_status = response.status
      missing_target_response = response.parsed_body

      get "/u/check_username.json",
          params: {
            username: target_user.username,
            for_user_id: target_user.id,
          }

      expect([existing_target_status, missing_target_status, response.status]).to eq(
        [200, 200, 200],
      )
      expect(existing_target_response).to eq(missing_target_response)
      expect(response.parsed_body["available"]).to eq(false)
    end

    it "allows a new account to check its own username and avatar" do
      sign_in(user1)

      get "/u/check_username.json", params: { username: user1.username, for_user_id: user1.id }

      expect(response.status).to eq(200)
      expect(response.parsed_body["available"]).to eq(true)
      expect(response.parsed_body["avatar_template"]).to eq(User.default_template(user1.username))
    end

    it "rejects account-specific checks when username editing is forbidden" do
      sign_in(user1)
      SiteSetting.username_change_period = 0

      get "/u/check_username.json", params: { username: "AvailableName", for_user_id: user1.id }

      expect(response.status).to eq(403)
    end

    it "raises an error without any parameters" do
      get "/u/check_username.json"
      expect(response.status).to eq(400)
    end

    describe "rate limiting" do
      before { RateLimiter.enable }

      it "reports a taken username as available once the per IP limit is exceeded" do
        60.times { get "/u/check_username.json", params: { username: user1.username } }
        expect(response.parsed_body["available"]).to eq(false)

        get "/u/check_username.json", params: { username: user1.username }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq("available" => true)
      end

      it "does not rate limit staff" do
        sign_in(moderator)

        61.times { get "/u/check_username.json", params: { username: user1.username } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["available"]).to eq(false)
      end
    end

    describe "when new registrations are closed" do
      it "denies anonymous requests when new registrations are disabled" do
        SiteSetting.allow_new_registrations = false

        get "/u/check_username.json", params: { username: user1.username }

        expect(response.status).to eq(403)
      end

      it "denies anonymous requests when DiscourseConnect is enabled" do
        SiteSetting.discourse_connect_url = "http://example.com/sso"
        SiteSetting.discourse_connect_secret = "sso_secret_12345"
        SiteSetting.enable_discourse_connect = true

        get "/u/check_username.json", params: { username: user1.username }

        expect(response.status).to eq(403)
      end

      it "still answers logged in users" do
        SiteSetting.allow_new_registrations = false
        sign_in(user1)

        get "/u/check_username.json", params: { username: "BruceWayne" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["available"]).to eq(true)
      end
    end

    shared_examples "when username is unavailable" do
      it "returns unavailable with a suggested username" do
        expect(response.status).to eq(200)
        expect(response.parsed_body["available"]).to eq(false)
        expect(response.parsed_body["suggestion"]).to be_present
      end
    end

    shared_examples "when username is available" do
      it "returns the username's availability" do
        expect(response.status).to eq(200)
        expect(response.parsed_body["available"]).to eq(true)
        expect(response.parsed_body["avatar_template"]).to eq(
          User.default_template(request.params[:username]),
        )
      end
    end

    it "returns nothing when given an email param but no username" do
      get "/u/check_username.json", params: { email: "dood@example.com" }
      expect(response.status).to eq(200)
    end

    it "rejects an array email when checking username availability" do
      SiteSetting.hide_email_address_taken = false
      Rails.configuration.stubs(:developer_emails).returns(["dev@example.com"])

      get "/u/check_username.json",
          params: {
            username: "someuser98767",
            email: ["dev@example.com"],
          }

      expect(response.status).to eq(400)
    end

    it "allows an empty email when checking username availability" do
      SiteSetting.hide_email_address_taken = false

      get "/u/check_username.json", params: { username: "someuser98767", email: "" }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("available" => true, "is_developer" => false)
    end

    context "when username is available" do
      before { get "/u/check_username.json", params: { username: "BruceWayne" } }

      include_examples "when username is available"
    end

    context "when username is unavailable" do
      before { get "/u/check_username.json", params: { username: user1.username } }

      include_examples "when username is unavailable"
    end

    describe "reserved usernames" do
      before { SiteSetting.reserved_usernames = SiteSetting.reserved_usernames + "|reserved" }

      context "when checking a reserved username" do
        before { get "/u/check_username.json", params: { username: "reserved" } }

        include_examples "when username is unavailable"
      end

      context "when checking a reserved username as an admin" do
        before { sign_in(admin) }

        context "when user already exists" do
          fab!(:user) { Fabricate(:user, username: "reserved") }
          before { get "/u/check_username.json", params: { username: "reserved" } }

          include_examples "when username is unavailable"
        end

        context "when user does not exist" do
          before { get "/u/check_username.json", params: { username: "reserved" } }

          include_examples "when username is available"
        end
      end
    end

    shared_examples "checking an invalid username" do
      it "returns an error without an availability key" do
        expect(response.status).to eq(200)
        expect(response.parsed_body["available"]).to eq(nil)
        expect(response.parsed_body["errors"]).to be_present
        expect(response.parsed_body).not_to have_key("avatar_template")
      end
    end

    context "when has invalid characters" do
      before { get "/u/check_username.json", params: { username: "bad username" } }

      include_examples "checking an invalid username"

      it "returns the invalid-characters message" do
        expect(response.status).to eq(200)
        expect(response.parsed_body["errors"]).to include(I18n.t(:"user.username.characters"))
      end
    end

    context "when is too long" do
      before do
        get "/u/check_username.json",
            params: {
              username: SecureRandom.alphanumeric(SiteSetting.max_username_length.to_i + 1),
            }
      end

      include_examples "checking an invalid username"

      it 'returns the "too long" message' do
        expect(response.status).to eq(200)
        expect(response.parsed_body["errors"]).to include(
          I18n.t(:"user.username.long", count: SiteSetting.max_username_length),
        )
      end
    end

    describe "different case of existing username" do
      context "when it's my username" do
        fab!(:user) { Fabricate(:user, username: "hansolo") }
        before do
          sign_in(user)

          get "/u/check_username.json", params: { username: "HanSolo" }
        end

        include_examples "when username is available"
      end

      context "when it's someone else's username" do
        fab!(:user) { Fabricate(:user, username: "hansolo") }
        fab!(:someone_else, :user)
        before do
          sign_in(someone_else)

          get "/u/check_username.json", params: { username: "HanSolo" }
        end

        include_examples "when username is unavailable"
      end

      context "when an admin changing it for someone else" do
        fab!(:user) { Fabricate(:user, username: "hansolo") }
        before do
          sign_in(admin)

          get "/u/check_username.json", params: { username: "HanSolo", for_user_id: user.id }
        end

        include_examples "when username is available"
      end

      context "when a moderator changing it for someone else" do
        fab!(:user) { Fabricate(:user, username: "hansolo") }
        before do
          sign_in(moderator)

          get "/u/check_username.json", params: { username: "HanSolo", for_user_id: user.id }
        end

        include_examples "when username is available"
      end
    end
  end

  describe "#generate_random_username" do
    before { SiteSetting.enable_random_usernames = true }

    it "returns a generated username" do
      get "/u/random-username.json"

      expect(response.status).to eq(200)
      username = response.parsed_body["username"]
      expect(username).to match(/\A[A-Z][a-z]+[A-Z][a-z]+\d+\z/)
      expect(response.parsed_body["avatar_template"]).to eq(User.default_template(username))
    end

    context "when login is required" do
      before { SiteSetting.login_required = true }

      it "rejects an anonymous request without a verified signup continuation" do
        get "/u/random-username.json"

        expect(response.status).to eq(403)
      end

      it "allows a verified passwordless signup continuation" do
        SiteSetting.enable_local_logins_via_code = true
        SiteSetting.must_approve_users = true
        login_code = EmailLoginCode.generate!(email: "newuser@example.com")

        post "/session/login-code/verify.json",
             params: {
               email: login_code.email,
               login_code: login_code.code,
             }
        signup_token = response.parsed_body["signup_token"]

        get "/u/random-username.json", headers: { "X-Discourse-Signup-Token" => signup_token }

        expect(response.status).to eq(200)
        expect(response.parsed_body["username"]).to be_present
        expect(User.find_by_email(login_code.email)).to be_nil
        expect(session[:current_user_id]).to be_nil
      end

      it "allows a verified email code signup that is choosing a username" do
        SiteSetting.enable_local_logins_via_code = true
        login_code = EmailLoginCode.generate!(email: "newuser@example.com")

        post "/session/login-code/verify.json",
             params: {
               email: login_code.email,
               login_code: login_code.code,
             }
        expect(response.parsed_body["username_required"]).to eq(true)

        get "/u/random-username.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["username"]).to be_present
        expect(User.find_by_email(login_code.email)).to be_nil
        expect(session[:current_user_id]).to be_nil
      end

      it "allows a verified invite code signup that is choosing a username" do
        SiteSetting.enable_local_logins_via_code = true
        invite = Fabricate(:invite, email: "invited@example.com")
        login_code = EmailLoginCode.generate!(email: invite.email)

        post "/session/login-code/verify.json",
             params: {
               invite_key: invite.invite_key,
               login_code: login_code.code,
             }
        expect(response.parsed_body["username_required"]).to eq(true)

        get "/u/random-username.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["username"]).to be_present
        expect(invite.reload).not_to be_redeemed
      end

      it "rejects an email code signup that entered the wrong code" do
        SiteSetting.enable_local_logins_via_code = true
        login_code = EmailLoginCode.generate!(email: "newuser@example.com")
        wrong_code = login_code.code == "000000" ? "000001" : "000000"

        post "/session/login-code/verify.json",
             params: {
               email: login_code.email,
               login_code: wrong_code,
             }
        expect(response.parsed_body["username_required"]).to be_nil

        get "/u/random-username.json"

        expect(response.status).to eq(403)
      end
    end

    it "keeps an uploaded avatar when generating a username" do
      user = Fabricate(:user)
      upload = Fabricate(:upload, user:)
      user.update!(uploaded_avatar_id: upload.id)
      sign_in(user)

      get "/u/random-username.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["avatar_template"]).to eq(user.avatar_template)
    end

    it "rate limits requests per IP" do
      RateLimiter.enable

      20.times { get "/u/random-username.json" }
      get "/u/random-username.json"

      expect(response.status).to eq(429)
    end

    it "404s when random usernames are disabled" do
      SiteSetting.enable_random_usernames = false

      get "/u/random-username.json"

      expect(response.status).to eq(404)
    end

    it "reports an error when the word lists can no longer produce a username" do
      # Unicode words pass validation while unicode usernames are on, then stop
      # being usable once the site turns them off.
      SiteSetting.unicode_usernames = true
      SiteSetting.random_username_adjectives = "静か"
      SiteSetting.random_username_nouns = "隼"
      SiteSetting.unicode_usernames = false

      get "/u/random-username.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("random_username.unavailable"),
      )
    end
  end

  describe "#check_email" do
    it "returns success if hide_email_address_taken is true" do
      SiteSetting.hide_email_address_taken = true

      get "/u/check_email.json", params: { email: user1.email }
      expect(response.parsed_body["success"]).to be_present
    end

    it "returns success if email is empty" do
      get "/u/check_email.json"
      expect(response.parsed_body["success"]).to be_present
    end

    it "returns failure if email is not valid" do
      get "/u/check_email.json", params: { email: "invalid" }
      expect(response.parsed_body["failed"]).to be_present
    end

    it "returns failure if email exists" do
      get "/u/check_email.json", params: { email: user1.email }
      expect(response.parsed_body["failed"]).to be_present

      get "/u/check_email.json", params: { email: user1.email.upcase }
      expect(response.parsed_body["failed"]).to be_present
    end

    it "returns success if email does not exists" do
      get "/u/check_email.json", params: { email: "available@example.com" }
      expect(response.parsed_body["success"]).to be_present
    end

    it "return success if user email is taken by staged user" do
      get "/u/check_email.json", params: { email: Fabricate(:staged).email }
      expect(response.parsed_body["success"]).to be_present
    end

    it "returns failure with alias error when email is a normalized alias and normalize_emails is enabled" do
      SiteSetting.normalize_emails = true
      local_part, domain = user1.email.split("@", 2)

      get "/u/check_email.json", params: { email: "#{local_part}+alias@#{domain}" }

      expect(response.parsed_body["failed"]).to be_present
      expect(response.parsed_body["errors"]).to eq(
        [User.new.errors.full_message(:email, I18n.t("user.email.alias_taken"))],
      )
    end

    it "returns success when email is a normalized alias and normalize_emails is disabled" do
      SiteSetting.normalize_emails = false
      local_part, domain = user1.email.split("@", 2)

      get "/u/check_email.json", params: { email: "#{local_part}+alias@#{domain}" }

      expect(response.parsed_body["success"]).to be_present
    end

    it "rate limits requests per IP instead of failing open" do
      RateLimiter.enable

      10.times { get "/u/check_email.json", params: { email: "available@example.com" } }
      get "/u/check_email.json", params: { email: user1.email }

      expect(response.status).to eq(429)
      expect(response.headers["Retry-After"]).to be_present
      expect(response.parsed_body["success"]).to be_blank
      expect(response.parsed_body["extras"]["wait_seconds"]).to be > 0
    end
  end

  describe "#invited" do
    it "respects the inviter's profile visibility" do
      SiteSetting.allow_users_to_hide_profile = true
      inviter = Fabricate(:user, trust_level: TrustLevel[2])
      invite = Fabricate(:invite, invited_by: inviter)
      Fabricate(:invited_user, invite: invite, user: invitee)
      sign_in(Fabricate(:user, trust_level: TrustLevel[2]))

      get "/u/#{inviter.username}/invited.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["invites"].first["user"]["id"]).to eq(invitee.id)
      expect(response.parsed_body["counts"]["redeemed"]).to eq(1)

      inviter.user_option.update!(hide_profile: true)

      get "/u/#{inviter.username}/invited.json"

      expect(response.parsed_body["invites"]).to be_nil
      expect(response.status).to eq(404)
      expect(response.parsed_body).not_to have_key("counts")
    end

    it "allows owners and staff to view a hidden profile's invitations" do
      SiteSetting.allow_users_to_hide_profile = true
      inviter = Fabricate(:user, trust_level: TrustLevel[2])
      inviter.user_option.update!(hide_profile: true)
      invite = Fabricate(:invite, invited_by: inviter)
      Fabricate(:invited_user, invite: invite, user: invitee)

      [inviter, moderator, admin].each do |viewer|
        sign_in(viewer)

        get "/u/#{inviter.username}/invited.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["invites"].first["user"]["id"]).to eq(invitee.id)
        expect(response.parsed_body["counts"]["redeemed"]).to eq(1)
      end
    end

    it "protects hidden profile counts across invitation filters" do
      SiteSetting.allow_users_to_hide_profile = true
      inviter = Fabricate(:user, trust_level: TrustLevel[2])
      inviter.user_option.update!(hide_profile: true)
      invite = Fabricate(:invite, invited_by: inviter)
      Fabricate(:invited_user, invite: invite, user: invitee)
      sign_in(Fabricate(:user, trust_level: TrustLevel[2]))

      %w[redeemed pending expired].each do |filter|
        get "/u/#{inviter.username}/invited/#{filter}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body).not_to have_key("invites")
        expect(response.parsed_body).not_to have_key("counts")
      end
    end

    it "fails for anonymous users" do
      get "/u/#{user1.username}/invited.json", params: { username: user1.username }

      expect(response.status).to eq(403)
    end

    it "returns success" do
      user = Fabricate(:user, trust_level: TrustLevel[2])
      Fabricate(:invite, invited_by: user)

      sign_in(user)
      get "/u/#{user.username}/invited.json", params: { username: user.username }

      expect(response.status).to eq(200)
      expect(response.parsed_body["counts"]["pending"]).to eq(1)
      expect(response.parsed_body["counts"]["total"]).to eq(1)
    end

    it "filters by all if viewing self" do
      inviter = Fabricate(:user, trust_level: TrustLevel[2])
      sign_in(inviter)

      Fabricate(:invite, email: "billybob@example.com", invited_by: inviter)
      redeemed_invite = Fabricate(:invite, email: "jimtom@example.com", invited_by: inviter)
      Fabricate(:invited_user, invite: redeemed_invite, user: invitee)

      get "/u/#{inviter.username}/invited.json", params: { filter: "pending", search: "billybob" }
      expect(response.status).to eq(200)

      invites = response.parsed_body["invites"]
      expect(invites.size).to eq(1)
      expect(invites.first).to include("email" => "billybob@example.com")

      get "/u/#{inviter.username}/invited.json",
          params: {
            filter: "redeemed",
            search: invitee.username,
          }
      expect(response.status).to eq(200)

      invites = response.parsed_body["invites"]
      expect(invites.size).to eq(1)
      expect(invites[0]["user"]).to be_present
    end

    it "hides last seen timestamps for hidden profiles" do
      SiteSetting.allow_users_to_hide_profile = true

      inviter = Fabricate(:user, trust_level: TrustLevel[2])
      hidden_invitee = Fabricate(:user, last_seen_at: 1.hour.ago)
      hidden_invitee.user_option.update!(hide_profile: true)
      visible_invitee = Fabricate(:user, last_seen_at: 2.hours.ago)

      [hidden_invitee, visible_invitee].each do |redeemed_user|
        invite = Fabricate(:invite, invited_by: inviter)
        Fabricate(:invited_user, invite: invite, user: redeemed_user)
      end

      sign_in(inviter)
      get "/u/#{inviter.username}/invited.json"

      expect(response.status).to eq(200)

      invited_users = response.parsed_body["invites"].map { |invite| invite["user"] }
      hidden_user_record =
        invited_users.find { |invited_user| invited_user["id"] == hidden_invitee.id }
      visible_user_record =
        invited_users.find { |invited_user| invited_user["id"] == visible_invitee.id }

      expect(hidden_user_record).to be_present
      expect(visible_user_record).to be_present
      expect(hidden_user_record).not_to include("last_seen_at")
      expect(visible_user_record).to include("last_seen_at")
    end

    it "doesn't filter by email if another regular user" do
      inviter = Fabricate(:user, trust_level: TrustLevel[2])
      sign_in(Fabricate(:user, trust_level: TrustLevel[2]))

      Fabricate(:invite, email: "billybob@example.com", invited_by: inviter)
      redeemed_invite = Fabricate(:invite, email: "jimtom@example.com", invited_by: inviter)
      Fabricate(:invited_user, invite: redeemed_invite, user: invitee)

      get "/u/#{inviter.username}/invited.json", params: { filter: "pending", search: "billybob" }
      expect(response.status).to eq(200)

      invites = response.parsed_body["invites"]
      expect(invites.size).to eq(0)

      get "/u/#{inviter.username}/invited.json",
          params: {
            filter: "redeemed",
            search: invitee.username,
          }
      expect(response.status).to eq(200)

      invites = response.parsed_body["invites"]
      expect(invites.size).to eq(1)
      expect(invites[0]["user"]).to be_present
    end

    it "filters by email if staff" do
      inviter = Fabricate(:user, trust_level: 2)
      sign_in(moderator)

      invite_1 = Fabricate(:invite, email: "billybob@example.com", invited_by: inviter)
      invitee_1 = Fabricate(:user)
      Fabricate(:invited_user, invite: invite_1, user: invitee_1)
      invite_2 = Fabricate(:invite, email: "jimtom@example.com", invited_by: inviter)
      invitee_2 = Fabricate(:user)
      Fabricate(:invited_user, invite: invite_2, user: invitee_2)

      get "/u/#{inviter.username}/invited.json", params: { search: "billybob" }
      expect(response.status).to eq(200)

      invites = response.parsed_body["invites"]
      expect(invites.size).to eq(1)
      expect(invites[0]["user"]).to include("id" => invitee_1.id)
    end

    context "with guest" do
      context "with pending invites" do
        it "does not return invites" do
          Fabricate(:invite, invited_by: inviter)

          get "/u/#{user1.username}/invited/pending.json"
          expect(response.status).to eq(403)
        end
      end

      context "with redeemed invites" do
        it "returns invited_users" do
          inviter = Fabricate(:user, trust_level: TrustLevel[2])
          sign_in(inviter)
          invite = Fabricate(:invite, invited_by: inviter)
          _invited_user = Fabricate(:invited_user, invite: invite, user: invitee)

          get "/u/#{inviter.username}/invited.json"
          expect(response.status).to eq(200)

          invites = response.parsed_body["invites"]
          expect(invites.size).to eq(1)
          expect(invites[0]).to include("id" => invite.id)
        end
      end
    end

    context "with authenticated user" do
      context "with pending invites" do
        context "with permission to see pending invites" do
          it "returns invites" do
            inviter = Fabricate(:user, trust_level: TrustLevel[2])
            invite = Fabricate(:invite, invited_by: inviter)
            sign_in(inviter)

            get "/u/#{inviter.username}/invited/pending.json"
            expect(response.status).to eq(200)

            invites = response.parsed_body["invites"]
            expect(invites.size).to eq(1)
            expect(invites.first).to include("email" => invite.email)
            expect(response.parsed_body["can_see_invite_details"]).to eq(true)
          end
        end

        context "without permission to see pending invites" do
          it "does not return invites" do
            user = sign_in(Fabricate(:user))
            Fabricate(:invite, invited_by: inviter)
            stub_guardian(user) do |guardian|
              guardian.stubs(:can_see_invite_details?).with(inviter).returns(false)
            end

            get "/u/#{inviter.username}/invited/pending.json"
            expect(response.status).to eq(422)
          end
        end

        context "with permission to see invite links" do
          it "returns own invites" do
            inviter = sign_in(Fabricate(:user, trust_level: TrustLevel[2]))
            invite =
              Fabricate(
                :invite,
                invited_by: inviter,
                email: nil,
                max_redemptions_allowed: 5,
                expires_at: 1.month.from_now,
                emailed_status: Invite.emailed_status_types[:not_required],
              )

            get "/u/#{inviter.username}/invited/pending.json"
            expect(response.status).to eq(200)

            invites = response.parsed_body["invites"]
            expect(invites.size).to eq(1)
            expect(invites.first).to include("id" => invite.id, "invite_key" => invite.invite_key)
            expect(response.parsed_body["can_see_invite_details"]).to eq(true)
          end

          it "allows admin to see invites" do
            inviter = Fabricate(:user, trust_level: 2)
            _admin = sign_in(Fabricate(:admin))
            invite =
              Fabricate(
                :invite,
                invited_by: inviter,
                email: nil,
                max_redemptions_allowed: 5,
                expires_at: 1.month.from_now,
                emailed_status: Invite.emailed_status_types[:not_required],
              )

            get "/u/#{inviter.username}/invited/pending.json"
            expect(response.status).to eq(200)

            invites = response.parsed_body["invites"]
            expect(invites.size).to eq(1)
            expect(invites.first).to include("id" => invite.id)
            expect(response.parsed_body["can_see_invite_details"]).to eq(true)
          end
        end

        context "without permission to see invite links" do
          it "does not return invites" do
            _user = Fabricate(:user, trust_level: 2)
            inviter = admin
            Fabricate(
              :invite,
              invited_by: inviter,
              email: nil,
              max_redemptions_allowed: 5,
              expires_at: 1.month.from_now,
              emailed_status: Invite.emailed_status_types[:not_required],
            )

            get "/u/#{inviter.username}/invited/pending.json"
            expect(response.status).to eq(403)
          end
        end

        context "when viewing another user's pending invites as a moderator" do
          fab!(:inviting_admin, :admin)

          it "does not expose the invite key or link" do
            invite =
              Fabricate(
                :invite,
                invited_by: inviting_admin,
                email: nil,
                max_redemptions_allowed: 1,
                expires_at: 1.month.from_now,
                emailed_status: Invite.emailed_status_types[:not_required],
              )

            sign_in(moderator)
            get "/u/#{inviting_admin.username}/invited/pending.json"

            expect(response.status).to eq(200)
            expect(response.parsed_body["can_see_invite_details"]).to eq(true)

            invite_json = response.parsed_body["invites"].first
            expect(invite_json).to include("id" => invite.id)
            expect(invite_json).not_to include("invite_key", "link")
          end

          it "still shows the invite key and link to admins" do
            invite =
              Fabricate(
                :invite,
                invited_by: inviting_admin,
                email: nil,
                max_redemptions_allowed: 1,
                expires_at: 1.month.from_now,
                emailed_status: Invite.emailed_status_types[:not_required],
              )

            sign_in(Fabricate(:admin))
            get "/u/#{inviting_admin.username}/invited/pending.json"

            expect(response.status).to eq(200)

            invite_json = response.parsed_body["invites"].first
            expect(invite_json).to include(
              "id" => invite.id,
              "invite_key" => invite.invite_key,
              "link" => invite.link,
            )
          end

          it "cannot mint a moderator account by redeeming a harvested staff invite" do
            Fabricate(
              :invite,
              invited_by: inviting_admin,
              email: nil,
              max_redemptions_allowed: 1,
              moderator: true,
              expires_at: 1.month.from_now,
              emailed_status: Invite.emailed_status_types[:not_required],
            )
            accomplice = Fabricate(:user)

            sign_in(moderator)
            get "/u/#{inviting_admin.username}/invited/pending.json"
            harvested_key = response.parsed_body["invites"].first["invite_key"]

            sign_in(accomplice)
            # A withheld key is unredeemable; use an unknown key so the request stays routable.
            put "/invites/show/#{harvested_key.presence || "withheld"}.json"

            expect(accomplice.reload.moderator?).to eq(false)
          end

          it "cannot join an owners-only group by redeeming a harvested group invite" do
            group = Fabricate(:group, visibility_level: Group.visibility_levels[:owners])
            category = Fabricate(:private_category, group: group)
            topic = Fabricate(:topic, category: category)
            invite =
              Fabricate(
                :invite,
                invited_by: inviting_admin,
                email: nil,
                max_redemptions_allowed: 1,
                expires_at: 1.month.from_now,
                emailed_status: Invite.emailed_status_types[:not_required],
              )
            InvitedGroup.create!(invite: invite, group: group)

            sign_in(moderator)
            get "/u/#{inviting_admin.username}/invited/pending.json"
            harvested_key = response.parsed_body["invites"].first["invite_key"]

            # A withheld key is unredeemable; use an unknown key so the request stays routable.
            put "/invites/show/#{harvested_key.presence || "withheld"}.json"

            expect(GroupUser.where(user: moderator, group: group)).to be_empty
            expect(moderator.reload.guardian.can_see?(topic)).to eq(false)
          end
        end
      end

      context "with redeemed invites" do
        it "returns invites" do
          sign_in(moderator)
          invite = Fabricate(:invite, invited_by: inviter)
          Fabricate(:invited_user, invite: invite, user: invitee)

          get "/u/#{inviter.username}/invited.json"
          expect(response.status).to eq(200)

          invites = response.parsed_body["invites"]
          expect(invites.size).to eq(1)
          expect(invites[0]).to include("id" => invite.id)
        end
      end

      context "with expired invites" do
        it "returns an empty list without permission to see invite details" do
          viewer = Fabricate(:user, trust_level: TrustLevel[2])
          sign_in(viewer)
          Fabricate(:invite, invited_by: inviter, expires_at: 1.day.ago)

          get "/u/#{inviter.username}/invited/expired.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body["can_see_invite_details"]).to eq(false)
          expect(response.parsed_body["invites"]).to eq([])
          expect(response.parsed_body["counts"]).to include(
            "pending" => 0,
            "expired" => 0,
            "total" => 0,
          )
        end
      end
    end
  end
end
