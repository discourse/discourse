# frozen_string_literal: true

require "rotp"

RSpec.describe SessionController do
  let(:user) { Fabricate(:user) }
  let(:email_token) { Fabricate(:email_token, user: user) }

  fab!(:admin)
  let(:admin_email_token) { Fabricate(:email_token, user: admin) }

  before { SiteSetting.hide_email_address_taken = false }

  describe "logoff support" do
    it "can log off users cleanly" do
      user = Fabricate(:user)
      sign_in(user)

      UserAuthToken.destroy_all

      # we need a route that will call current user
      post "/drafts.json", params: {}
      expect(response.headers["Discourse-Logged-Out"]).to eq("1")
    end
  end

  describe "#become" do
    fab!(:user)

    describe "when in production mode" do
      before { Rails.env.stubs(:production?).returns(true) }

      it "does not work" do
        get "/session/#{user.username}/become"

        expect(response.status).to eq(403)
        expect(session[:current_user_id]).to be_blank
      end
    end

    describe "when in development mode" do
      before { Rails.env.stubs(:development?).returns(true) }

      it "signs in as the requested user" do
        get "/session/#{user.username}/become"

        expect(response).to be_redirect
        expect(session[:current_user_id]).to eq(user.id)
      end

      it "raises an error if the user is not found" do
        get "/session/invalid_user/become"

        expect(response.status).to eq(403)
        expect(response.body).to include("User invalid_user not found")
        expect(session[:current_user_id]).to be_blank
      end

      it "raises an error if the user is not active" do
        user.update!(active: false)

        get "/session/#{user.username}/become"

        expect(response.status).to eq(403)
        expect(response.body).to include("User #{user.username} is not active")
        expect(session[:current_user_id]).to be_blank
      end

      it "does not replay a queued anonymous action" do
        AnonymousAction.expects(:consume).never

        get "/session/#{user.username}/become"

        expect(response).to be_redirect
      end
    end
  end

  describe "#become_admin" do
    it "signs in as the first admin through the become endpoint" do
      Rails.env.stubs(:development?).returns(true)
      Fabricate(:admin)

      get "/session-become-admin/"

      expect(response).to redirect_to("/session/#{admin.username}/become")
      follow_redirect!
      expect(session[:current_user_id]).to eq(admin.id)
    end

    it "returns 404 outside development" do
      get "/session-become-admin/"

      expect(response.status).to eq(404)
    end

    it "returns 403 with setup instructions when impersonation is disabled" do
      original_value = ENV.delete("DISCOURSE_DEV_ALLOW_ANON_TO_IMPERSONATE")
      Rails.env.stubs(:development?).returns(true)

      get "/session-become-admin/"

      expect(response.status).to eq(403)
      expect(response.body).to include("export DISCOURSE_DEV_ALLOW_ANON_TO_IMPERSONATE=1")
    ensure
      ENV["DISCOURSE_DEV_ALLOW_ANON_TO_IMPERSONATE"] = original_value
    end

    it "returns 404 when there are no admins" do
      Rails.env.stubs(:development?).returns(true)
      admin.update!(admin: false)

      get "/session-become-admin/"

      expect(response.status).to eq(404)
    end
  end

  describe "#sso" do
    before do
      SiteSetting.discourse_connect_url = "http://example.com/discourse_sso"
      SiteSetting.discourse_connect_secret = "shjkfdhsfkjh"
      SiteSetting.enable_discourse_connect = true
    end

    it "redirects correctly" do
      get "/session/sso"
      expect(response.status).to eq(302)
      expect(response.location).to start_with(SiteSetting.discourse_connect_url)
    end
  end

  describe "#sso_login" do
    before do
      @sso_url = "http://example.com/discourse_sso"
      @sso_secret = "shjkfdhsfkjh"

      SiteSetting.discourse_connect_url = @sso_url
      SiteSetting.discourse_connect_secret = @sso_secret
      SiteSetting.enable_discourse_connect = true
    end

    let(:headers) { { host: Discourse.current_hostname } }

    def get_sso(return_path)
      nonce = SecureRandom.hex
      dso = DiscourseConnect.new(server_session:)
      dso.nonce = nonce
      dso.register_nonce(return_path)

      sso = DiscourseConnectBase.new
      sso.nonce = nonce
      sso.sso_secret = @sso_secret
      sso
    end

    context "when the configured secret is blank" do
      before { SiteSetting.discourse_connect_secret = "" }

      it "rejects a payload signed with an empty secret without logging in or creating a user" do
        sso = get_sso("/")
        sso.sso_secret = ""
        sso.external_id = "1337"
        sso.email = "someone@example.com"
        sso.name = "Some One"
        sso.username = "someone"
        sso.admin = true

        expect {
          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        }.not_to change { User.count }

        expect(response.status).to eq(422)

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user).to eq(nil)
      end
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
        Fabricate(:single_sign_on_record, user: admin, external_id: "admin-external-id")
      end

      def admin_sso_params
        sso = get_sso("/")
        sso.external_id = "admin-external-id"
        sso.email = admin.email
        sso.username = admin.username
        Rack::Utils.parse_query(sso.payload)
      end

      it "does not log in the admin from an IP outside the allowlist" do
        get "/session/sso_login",
            params: admin_sso_params,
            headers: headers.merge("REMOTE_ADDR" => "203.0.113.9")

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(response.status).to eq(403)
        expect(logged_on_user).to be_nil
        expect(session[:current_user_id]).to be_blank
      end

      it "logs in the admin from an IP inside the allowlist" do
        get "/session/sso_login",
            params: admin_sso_params,
            headers: headers.merge("REMOTE_ADDR" => "198.51.100.7")

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(response.status).to eq(302)
        expect(logged_on_user).to eq(admin)
      end
    end

    context "when the user is suspended" do
      fab!(:suspended_user) do
        Fabricate(:user, name: "Original Name", suspended_till: 1.day.from_now)
      end

      before { SiteSetting.auth_overrides_name = true }

      def login_with_changed_profile
        sso = get_sso("/")
        sso.external_id = "suspended-external-id"
        sso.email = suspended_user.email
        sso.username = suspended_user.username
        sso.name = "Changed Name"
        sso.bio = "Changed bio"
        sso.website = "https://changed.example.com"
        sso.location = "Changed location"
        sso.avatar_url = "https://changed.example.com/avatar.png"

        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      end

      def expect_refusal_without_changes
        expect_not_enqueued_with(job: :download_avatar_from_url) { login_with_changed_profile }

        expect(response.status).to eq(403)
        expect(suspended_user.reload.name).to eq("Original Name")
        expect(suspended_user.user_profile).to have_attributes(
          bio_raw: nil,
          website: nil,
          location: nil,
        )
      end

      it "does not update a user who has logged in with DiscourseConnect before" do
        Fabricate(
          :single_sign_on_record,
          user: suspended_user,
          external_id: "suspended-external-id",
        )

        expect_refusal_without_changes
      end

      it "does not update or link a user matched by email" do
        expect_refusal_without_changes

        expect(suspended_user.single_sign_on_record).to be_nil
      end
    end

    context "when in staff writes only mode" do
      before { Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY) }

      it "allows staff to login" do
        sso = get_sso("/a/")
        sso.external_id = "666"
        sso.email = "bob@bob.com"
        sso.name = "Bob Bobson"
        sso.username = "bob"
        sso.admin = true

        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user).not_to eq(nil)
      end

      it 'doesn\'t allow non-staff to login' do
        sso = get_sso("/a/")
        sso.external_id = "666"
        sso.email = "bob@bob.com"
        sso.name = "Bob Bobson"
        sso.username = "bob"

        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user).to eq(nil)
      end
    end

    context "when the site is archived" do
      before { SiteSetting.site_archived = true }

      it "allows an existing user to log in via DiscourseConnect" do
        existing = Fabricate(:user, email: "existing@bob.com")
        Fabricate(:single_sign_on_record, user: existing, external_id: "existing-external-id")

        sso = get_sso("/a/")
        sso.external_id = "existing-external-id"
        sso.email = "existing@bob.com"
        sso.username = existing.username

        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

        expect(response.status).not_to eq(503)
        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user&.id).to eq(existing.id)
      end

      it "does not create a new user via DiscourseConnect (archive blocks account creation)" do
        sso = get_sso("/a/")
        sso.external_id = "666"
        sso.email = "bob@bob.com"
        sso.name = "Bob Bobson"
        sso.username = "bob"

        expect do
          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        end.not_to change { User.count }

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user).to eq(nil)
      end
    end

    it "does not create superfluous auth tokens when already logged in" do
      user = Fabricate(:user)
      sign_in(user)

      sso = get_sso("/")
      sso.email = user.email
      sso.external_id = "abc"
      sso.username = "sam"

      expect do
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user.id).to eq(user.id)
      end.not_to change { UserAuthToken.count }
    end

    it "never redirects back to the SSO path" do
      sso = get_sso("/session/sso?bla=1")
      sso.email = user.email
      sso.external_id = "abc"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("/")

      sso = get_sso("http://#{Discourse.current_hostname}/session/sso?bla=1")
      sso.email = user.email
      sso.external_id = "abc"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("/")
    end

    it "can handle invalid sso external ids due to blank" do
      sso = get_sso("/")
      sso.email = "test@test.com"
      sso.external_id = "   "
      sso.username = "sam"

      logger =
        track_log_messages do
          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        end

      expect(logger.warnings.length).to eq(0)
      expect(logger.errors.length).to eq(0)
      expect(logger.fatals.length).to eq(0)
      expect(response.status).to eq(500)
      expect(response.body).to include(I18n.t("discourse_connect.blank_id_error"))
    end

    it "can handle invalid sso email validation errors" do
      SiteSetting.blocked_email_domains = "test.com"
      sso = get_sso("/")
      sso.email = "test@test.com"
      sso.external_id = "123"
      sso.username = "sam"

      logger =
        track_log_messages do
          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        end

      expect(logger.warnings.length).to eq(0)
      expect(logger.errors.length).to eq(0)
      expect(logger.fatals.length).to eq(0)
      expect(response.status).to eq(500)
      expect(response.body).to include(
        I18n.t("discourse_connect.email_error", email: ERB::Util.html_escape("test@test.com")),
      )
    end

    it "can handle invalid sso external ids due to banned word" do
      sso = get_sso("/")
      sso.email = "test@test.com"
      sso.external_id = "nil"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

      expect(response.status).to eq(500)
    end

    it "can take over an account" do
      user = Fabricate(:user, email: "bill@bill.com")

      sso = get_sso("/")
      sso.email = user.email
      sso.external_id = "abc"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

      expect(response).to redirect_to("/")
      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user.email).to eq(user.email)
      expect(logged_on_user.single_sign_on_record.external_id).to eq("abc")
      expect(logged_on_user.single_sign_on_record.external_username).to eq("sam")

      # we are updating the email ... ensure auto group membership works

      sign_out

      SiteSetting.email_editable = false
      SiteSetting.auth_overrides_email = true

      group = Fabricate(:group, name: :bob, automatic_membership_email_domains: "jane.com")
      sso = get_sso("/")
      sso.email = "hello@jane.com"
      sso.external_id = "abc"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

      logged_on_user = Discourse.current_user_provider.new(request.env).current_user

      expect(logged_on_user.email).to eq("hello@jane.com")
      expect(group.users.count).to eq(1)
    end

    def sso_for_ip_specs
      sso = get_sso("/a/")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"
      sso
    end

    it "respects IP restrictions on create" do
      ScreenedIpAddress.all.destroy_all
      get "/"
      _screened_ip =
        Fabricate(
          :screened_ip_address,
          ip_address: request.remote_ip,
          action_type: ScreenedIpAddress.actions[:block],
        )

      sso = sso_for_ip_specs
      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user).to eq(nil)
    end

    it "respects IP restrictions on login" do
      ScreenedIpAddress.all.destroy_all
      get "/"
      sso = sso_for_ip_specs
      DiscourseConnect.parse(sso.payload, server_session:).lookup_or_create_user(request.remote_ip)

      sso = sso_for_ip_specs
      _screened_ip =
        Fabricate(
          :screened_ip_address,
          ip_address: request.remote_ip,
          action_type: ScreenedIpAddress.actions[:block],
        )

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user).to be_blank
    end

    it "respects email restrictions" do
      sso = get_sso("/a/")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      ScreenedEmail.block("bob@bob.com")
      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user).to eq(nil)
    end

    it "allows you to create an admin account" do
      sso = get_sso("/a/")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"
      sso.custom_fields["shop_url"] = "http://my_shop.com"
      sso.custom_fields["shop_name"] = "Sam"
      sso.admin = true

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user.admin).to eq(true)
    end

    it "does not redirect offsite" do
      sso = get_sso("#{Discourse.base_url}//site.com/xyz")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("#{Discourse.base_url}//site.com/xyz")
    end

    it "redirects to a non-relative url" do
      sso = get_sso("#{Discourse.base_url}/b/")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("/b/")
    end

    it "redirects to random url if it is allowed" do
      SiteSetting.discourse_connect_allowed_redirect_domains = "gusundtrout.com|foobar.com"

      sso = get_sso("https://gusundtrout.com")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("https://gusundtrout.com")
    end

    it "allows wildcard character to redirect to any domain" do
      SiteSetting.discourse_connect_allowed_redirect_domains = "*|foo.com"

      sso = get_sso("https://foobar.com")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("https://foobar.com")
    end

    it "does not allow wildcard character in domains" do
      SiteSetting.discourse_connect_allowed_redirect_domains = "*.foobar.com|foobar.com"

      sso = get_sso("https://sub.foobar.com")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("/")
    end

    it "redirects protocol-relative external return paths to root" do
      sso = get_sso("//eviltrout.com")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("/")
    end

    it "redirects absolute external return paths to root" do
      sso = get_sso("http://eviltrout.com")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response).to redirect_to("/")
    end

    it "creates a user but ignores auto_approve_email_domains site setting when must_approve_users site setting is not enabled" do
      SiteSetting.auto_approve_email_domains = "discourse.com"

      sso = get_sso("/a/")
      sso.external_id = "666"
      sso.email = "sam@discourse.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"

      events =
        DiscourseEvent.track_events do
          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

          expect(response).to redirect_to("/a/")
        end

      expect(events.map { |event| event[:event_name] }).to include(
        :user_logged_in,
        :user_first_logged_in,
      )

      logged_on_user = Discourse.current_user_provider.new(request.env).current_user

      # ensure nothing is transient
      logged_on_user = User.find(logged_on_user.id)

      expect(logged_on_user.admin).to eq(false)
      expect(logged_on_user.email).to eq("sam@discourse.com")
      expect(logged_on_user.name).to eq("Sam Saffron")
      expect(logged_on_user.username).to eq("sam")
      expect(logged_on_user.approved).to eq(false)
      expect(logged_on_user.active).to eq(true)

      expect(logged_on_user.single_sign_on_record.external_id).to eq("666")
      expect(logged_on_user.single_sign_on_record.external_username).to eq("sam")
    end

    context "when must_approve_users site setting has been enabled" do
      before { SiteSetting.must_approve_users = true }

      it "creates a user but does not approve when user's email domain does not match a domain in auto_approve_email_domains site settings" do
        SiteSetting.auto_approve_email_domains = "discourse.com"

        sso = get_sso("/a/")
        sso.external_id = "666"
        sso.email = "sam@discourse.org"
        sso.name = "Sam Saffron"
        sso.username = "sam"

        expect do
          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

          expect(response.status).to eq(403)
          expect(response.body).to include(I18n.t("discourse_connect.account_not_approved"))
        end.to change { User.count }.by(1)

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user

        expect(logged_on_user).to eq(nil)

        user = User.last

        expect(user.admin).to eq(false)
        expect(user.email).to eq("sam@discourse.org")
        expect(user.name).to eq("Sam Saffron")
        expect(user.username).to eq("sam")
        expect(user.approved).to eq(false)
        expect(user.active).to eq(true)

        expect(user.single_sign_on_record.external_id).to eq("666")
        expect(user.single_sign_on_record.external_username).to eq("sam")
      end

      it "creates and approves a user when user's email domain matches a domain in auto_approve_email_domains site settings" do
        SiteSetting.auto_approve_email_domains = "discourse.com"

        sso = get_sso("/a/")
        sso.external_id = "666"
        sso.email = "sam@discourse.com"
        sso.name = "Sam Saffron"
        sso.username = "sam"

        events =
          DiscourseEvent.track_events do
            get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

            expect(response).to redirect_to("/a/")
          end

        expect(events.map { |event| event[:event_name] }).to include(
          :user_logged_in,
          :user_first_logged_in,
        )

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user

        # ensure nothing is transient
        logged_on_user = User.find(logged_on_user.id)

        expect(logged_on_user.admin).to eq(false)
        expect(logged_on_user.email).to eq("sam@discourse.com")
        expect(logged_on_user.name).to eq("Sam Saffron")
        expect(logged_on_user.username).to eq("sam")
        expect(logged_on_user.approved).to eq(true)
        expect(logged_on_user.active).to eq(true)

        expect(logged_on_user.single_sign_on_record.external_id).to eq("666")
        expect(logged_on_user.single_sign_on_record.external_username).to eq("sam")
      end

      context "when the email of an automatically approved user is overridden" do
        fab!(:user) do
          Fabricate(
            :user,
            email: "sam@discourse.com",
            active: false,
            approved: true,
            approved_by: Discourse.system_user,
          )
        end

        before do
          SiteSetting.auto_approve_email_domains = "discourse.com|discourse.org"
          SiteSetting.email_editable = false
          SiteSetting.auth_overrides_email = true
          user.create_single_sign_on_record!(external_id: "666", last_payload: "")
        end

        def login_with_email(email, moderator: nil)
          sso = get_sso("/a/")
          sso.external_id = "666"
          sso.email = email
          sso.require_activation = true
          sso.moderator = moderator

          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        end

        it "requires staff approval when the new domain does not qualify for automatic approval" do
          Jobs.run_immediately!

          login_with_email("sam@example.com")

          expect(response.status).to eq(403)
          expect(response.body).to include(I18n.t("discourse_connect.account_not_approved"))
          expect(user.reload).to have_attributes(
            email: "sam@example.com",
            approved: false,
            approved_by: nil,
            approved_at: nil,
          )
          expect(ReviewableUser.pending.exists?(target: user)).to eq(true)
        end

        it "keeps the approval when the new domain qualifies for automatic approval" do
          login_with_email("sam@discourse.org ")

          expect(response).to redirect_to("/u/account-created")
          expect(user.reload).to have_attributes(email: "sam@discourse.org", approved: true)
        end

        it "keeps the approval when the user has been seen before" do
          user.update!(last_seen_at: 1.day.ago)

          login_with_email("sam@example.com")

          expect(response).to redirect_to("/u/account-created")
          expect(user.reload).to have_attributes(email: "sam@example.com", approved: true)
        end

        it "requires staff approval when the login deactivates an active user who was never seen" do
          user.update!(active: true)

          login_with_email("sam@example.com")

          expect(response.status).to eq(403)
          expect(user.reload).to have_attributes(active: false, approved: false)
        end

        it "requires staff approval when the same login removes the user's staff role" do
          user.update!(moderator: true)

          login_with_email("sam@example.com", moderator: false)

          expect(response.status).to eq(403)
          expect(user.reload).to have_attributes(moderator: false, approved: false)
        end

        it "keeps the approval when the same login grants a staff role" do
          login_with_email("sam@example.com", moderator: true)

          expect(response).to redirect_to("/u/account-created")
          expect(user.reload).to have_attributes(moderator: true, approved: true)
        end
      end
    end

    it "allows you to create an account" do
      group = Fabricate(:group, name: :bob, automatic_membership_email_domains: "bob.com")

      sso = get_sso("/a/")
      sso.external_id = "666"
      sso.email = "bob@bob.com"
      sso.name = "Sam Saffron"
      sso.username = "sam"
      sso.custom_fields["shop_url"] = "http://my_shop.com"
      sso.custom_fields["shop_name"] = "Sam"

      events =
        DiscourseEvent.track_events do
          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        end

      expect(events.map { |event| event[:event_name] }).to include(
        :user_logged_in,
        :user_first_logged_in,
      )

      expect(response).to redirect_to("/a/")

      logged_on_user = Discourse.current_user_provider.new(request.env).current_user

      expect(group.users.where(id: logged_on_user.id).count).to eq(1)

      # ensure nothing is transient
      logged_on_user = User.find(logged_on_user.id)

      expect(logged_on_user.admin).to eq(false)
      expect(logged_on_user.email).to eq("bob@bob.com")
      expect(logged_on_user.name).to eq("Sam Saffron")
      expect(logged_on_user.username).to eq("sam")

      expect(logged_on_user.single_sign_on_record.external_id).to eq("666")
      expect(logged_on_user.single_sign_on_record.external_username).to eq("sam")
      expect(logged_on_user.active).to eq(true)
      expect(logged_on_user.custom_fields["shop_url"]).to eq("http://my_shop.com")
      expect(logged_on_user.custom_fields["shop_name"]).to eq("Sam")
      expect(logged_on_user.custom_fields["bla"]).to eq(nil)
    end

    context "when an invitation is used" do
      let(:invite) { Fabricate(:invite, email: invite_email, invited_by: admin) }
      let(:invite_email) { nil }

      def login_with_sso(email: "bob@bob.com", require_activation: false)
        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = email
        sso.name = "Sam Saffron"
        sso.username = "sam"
        sso.require_activation = require_activation

        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers:
      end

      def login_with_sso_and_invite(invite_key = invite.invite_key, require_activation: false)
        server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY] = invite_key
        login_with_sso(require_activation:)
      end

      it "does not redeem an invite that was only loaded by the victim's browser" do
        invited_group = InvitedGroup.create!(invite: invite, group: Fabricate(:group))

        # A post containing `<img src="/invites/<key>">` makes every reader
        # load the invite page without any interaction.
        get "/invites/#{invite.invite_key}"

        login_with_sso

        expect(response.status).to eq(302)
        expect(invite.reload.redeemed?).to eq(false)

        user = User.find_by_email("bob@bob.com")
        expect(user.invited_user).to be_nil
        expect(GroupUser.exists?(user:, group: invited_group.group)).to eq(false)
      end

      it "does not block SSO login with an invite that was only loaded by the victim's browser" do
        invite.update!(email: "someotheremail@dave.com")

        get "/invites/#{invite.invite_key}"

        login_with_sso

        expect(response.status).to eq(302)
        expect(invite.reload.redeemed?).to eq(false)
      end

      it "does not redeem an invite key stored under the key the invite page used to write" do
        server_session["invite-key"] = invite.invite_key

        login_with_sso

        expect(response.status).to eq(302)
        expect(invite.reload.redeemed?).to eq(false)
        expect(User.find_by_email("bob@bob.com").invited_user).to be_nil
      end

      it "only uses the invite key for one login attempt" do
        Fabricate(:user, email: "bob@bob.com", suspended_till: 1.day.from_now)

        post "/invites/#{invite.invite_key}/sso"
        login_with_sso

        expect(response.status).to eq(403)
        expect(invite.reload.redeemed?).to eq(false)
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
      end

      it "redeems the invite when the invite page submits the invite key" do
        post "/invites/#{invite.invite_key}/sso"
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to eq(
          invite.invite_key,
        )

        login_with_sso

        expect(response.status).to eq(302)
        expect(invite.reload.redeemed?).to eq(true)
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
      end

      it "clears the invite key when validation fails so the next login succeeds" do
        invite.update!(email: "someotheremail@dave.com")

        post "/invites/#{invite.invite_key}/sso"

        login_with_sso
        expect(response.status).to eq(400)
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil

        login_with_sso
        expect(response.status).to eq(302)
      end

      it "clears the invite key when redemption fails so the next login succeeds" do
        invite.update!(domain: "example.com")

        post "/invites/#{invite.invite_key}/sso"

        login_with_sso
        expect(response.status).to eq(412)
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil

        login_with_sso
        expect(response.status).to eq(302)
      end

      it "redeems a domain-scoped invite when the provider uses uppercase in the email domain" do
        user = Fabricate(:user, email: "user@example.com")
        invite.update!(domain: "example.com")
        post "/invites/#{invite.invite_key}/sso"

        login_with_sso(email: "user@EXAMPLE.COM")

        expect(response).to redirect_to("/")
        expect(session[:current_user_id]).to eq(user.id)
        expect(invite.redeemed_by_user?(user)).to eq(true)
      end

      it "errors if the invite key is invalid" do
        login_with_sso_and_invite("wrong")
        expect(response.status).to eq(400)
        expect(response.body).to include(I18n.t("invite.not_found", base_url: Discourse.base_url))
        expect(invite.reload.redeemed?).to eq(false)
        expect(User.find_by_email("bob@bob.com")).to eq(nil)
      end

      it "errors if the invite has expired" do
        invite.update!(expires_at: 3.days.ago)
        login_with_sso_and_invite
        expect(response.status).to eq(400)
        expect(response.body).to include(I18n.t("invite.expired", base_url: Discourse.base_url))
        expect(invite.reload.redeemed?).to eq(false)
        expect(User.find_by_email("bob@bob.com")).to eq(nil)
      end

      it "errors if the invite has been redeemed already" do
        invite.update!(max_redemptions_allowed: 1, redemption_count: 1)
        login_with_sso_and_invite
        expect(response.status).to eq(400)
        expect(response.body).to include(
          I18n.t(
            "invite.not_found_template",
            site_name: SiteSetting.title,
            base_url: Discourse.base_url,
          ),
        )
        expect(invite.reload.redeemed?).to eq(true)
        expect(User.find_by_email("bob@bob.com")).to eq(nil)
      end

      it "errors if the invite is for a specific email and that email does not match the sso email" do
        invite.update!(email: "someotheremail@dave.com")
        login_with_sso_and_invite
        expect(response.status).to eq(400)
        expect(response.body).to include(
          I18n.t("invite.not_matching_email", base_url: Discourse.base_url),
        )
        expect(invite.reload.redeemed?).to eq(false)
        expect(User.find_by_email("bob@bob.com")).to eq(nil)
      end

      it "allows you to create an account and redeems the invite successfully, clearing the invite-key session" do
        login_with_sso_and_invite

        expect(response.status).to eq(302)
        expect(response).to redirect_to("/")
        expect(invite.reload.redeemed?).to eq(true)

        user = User.find_by_email("bob@bob.com")
        expect(user.active).to eq(true)
        expect(session[:current_user_id]).to eq(user.id)
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to eq(nil)
      end

      it "completes only the consumed PM invite when DiscourseConnect verifies the invited address" do
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        Fabricate(:post, topic: topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)
        staff_invite =
          Fabricate(:invite, invited_by: admin, email: pm_invite.email, moderator: true)
        user = Fabricate(:active_user, email: pm_invite.email)
        Fabricate(:single_sign_on_record, user: user, external_id: "666")

        login_with_sso_and_invite(pm_invite.invite_key, require_activation: true)
        expect(response).to redirect_to("/")
        expect(pm_invite.reload).to be_redeemed
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)

        login_with_sso
        expect(response).to redirect_to("/")
        expect(user.reload).to be_active
        expect(user).not_to be_moderator
        expect(staff_invite.reload).to be_redeemable
        expect(session[:current_user_id]).to eq(user.id)
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(200)

        topic.topic_allowed_users.where(user_id: user.id).destroy_all
        sign_out
        login_with_sso
        expect(response).to redirect_to("/")
        expect(session[:current_user_id]).to eq(user.id)
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)
      end

      it "redeems pending PM invites when the recipient retries a general invite after verification" do
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        Fabricate(:post, topic: topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)

        login_with_sso_and_invite(require_activation: true)
        expect(response).to redirect_to("/u/account-created")
        user = User.find_by_email("bob@bob.com")
        expect(user).not_to be_active
        expect(invite.reload).not_to be_redeemed
        expect(pm_invite.reload).not_to be_redeemed
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_blank
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)

        login_with_sso_and_invite
        expect(response).to redirect_to("/")
        expect(user.reload).to be_active
        expect(session[:current_user_id]).to eq(user.id)
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(200)
        expect(pm_invite.reload).to be_redeemed
      end

      it "completes the PM grant deferred by a general invite on a later verified login" do
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: admin)
        topic = Fabricate(:private_message_topic, user: admin)
        Fabricate(:post, topic: topic, user: admin)
        pm_invite.topics << topic
        revoked_topic = Fabricate(:private_message_topic, user: admin)
        pm_invite.topics << revoked_topic
        group = Fabricate(:group)
        pm_invite.groups << group
        user = Fabricate(:active_user, email: pm_invite.email)
        Fabricate(:single_sign_on_record, user: user, external_id: "666")

        login_with_sso_and_invite(require_activation: true)
        expect(response).to redirect_to("/")
        expect(invite.reload).to be_redeemed
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)

        revoked_topic.allowed_users << user
        expect(revoked_topic.remove_allowed_user(admin, user)).to eq(true)

        later_topic = Fabricate(:private_message_topic, user: admin)
        Fabricate(:post, topic: later_topic, user: admin)
        pm_invite.topics << later_topic

        login_with_sso
        expect(response).to redirect_to("/")
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(200)
        get "/t/#{later_topic.id}.json"
        expect(response.status).to eq(404)
        expect(TopicAllowedUser.exists?(user: user, topic: revoked_topic)).to eq(false)
        expect(group.users.exists?(user.id)).to eq(false)
        expect(pm_invite.reload).to be_redeemable
      end

      it "withholds deferred PM access when DiscourseConnect verifies a different address" do
        SiteSetting.auth_overrides_email = false
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        Fabricate(:post, topic: topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)
        user = Fabricate(:active_user, email: pm_invite.email)
        Fabricate(:single_sign_on_record, user: user, external_id: "666")

        login_with_sso_and_invite(pm_invite.invite_key, require_activation: true)
        expect(response).to redirect_to("/")
        expect(pm_invite.reload).to be_redeemed

        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = "verified@example.com"
        sso.require_activation = false
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/")
        expect(user.reload).to be_active
        expect(user.email).to eq(pm_invite.email)
        expect(session[:current_user_id]).to eq(user.id)

        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)

        sso.nonce = get_sso("/").nonce
        sso.email = user.email
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/")
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(200)

        topic.topic_allowed_users.where(user_id: user.id).destroy_all
        sso.nonce = get_sso("/").nonce
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)
      end

      it "consumes PM invites from different inviters on trusted login and preserves later removals" do
        pm_invites =
          2.times.map do
            inviter = Fabricate(:user, trust_level: TrustLevel[2])
            pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
            topic = Fabricate(:private_message_topic, user: inviter)
            Fabricate(:post, topic: topic, user: inviter)
            TopicInvite.create!(invite: pm_invite, topic: topic)
            pm_invite
          end
        topics = pm_invites.flat_map(&:topics)

        login_with_sso_and_invite

        user = User.find_by_email("bob@bob.com")
        expect(user).to be_active
        expect(session[:current_user_id]).to eq(user.id)
        expect(pm_invites.map { |pm_invite| pm_invite.reload.redemption_count }).to eq([1, 1])
        expect(TopicAllowedUser.where(user: user).pluck(:topic_id)).to contain_exactly(
          *topics.map(&:id),
        )

        TopicAllowedUser.where(user: user, topic: topics).destroy_all
        sign_out
        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = user.email
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

        expect(response).to redirect_to("/")
        expect(session[:current_user_id]).to eq(user.id)
        expect(TopicAllowedUser.where(user: user, topic: topics)).to be_empty
      end

      it "keeps a legacy PM removal in effect after DiscourseConnect login" do
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        Fabricate(:post, topic: topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)
        user = Fabricate(:active_user, email: pm_invite.email)
        Fabricate(:single_sign_on_record, user: user, external_id: "666")
        Fabricate(:invited_user, invite: invite, user: user, redeemed_at: Time.zone.now)
        TopicAllowedUser.create!(topic: topic, user: user).destroy!

        login_with_sso

        expect(response).to redirect_to("/")
        expect(session[:current_user_id]).to eq(user.id)
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)
        expect(pm_invite.reload).to be_redeemable
      end

      it "uses only the PM grant from a separate invite when a verified recipient awaits approval" do
        SiteSetting.must_approve_users = true
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: admin)
        topic = Fabricate(:private_message_topic, user: admin)
        Fabricate(:post, topic: topic, user: admin)
        pm_invite.topics << topic
        group = Fabricate(:group)
        pm_invite.groups << group

        login_with_sso_and_invite

        expect(response.status).to eq(403)
        user = User.find_by_email(pm_invite.email)
        expect(user).not_to be_approved
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(true)
        expect(group.users.exists?(user.id)).to eq(false)
        expect(pm_invite.reload).to be_redeemable
        expect(pm_invite.topics.exists?(topic.id)).to eq(false)
      end

      it "redeems the remaining group grant only after explicit acceptance with a verified address" do
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: admin)
        topic = Fabricate(:private_message_topic, user: admin)
        Fabricate(:post, topic: topic, user: admin)
        pm_invite.topics << topic
        group = Fabricate(:group)
        pm_invite.groups << group

        post "/invites/#{invite.invite_key}/sso"
        login_with_sso

        user = User.find_by_email(pm_invite.email)
        expect(invite.reload.redeemed_by_user?(user)).to eq(true)
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(true)
        expect(group.users.exists?(user.id)).to eq(false)
        expect(pm_invite.reload).to be_redeemable

        post "/invites/#{pm_invite.invite_key}/sso"
        login_with_sso(require_activation: true)

        expect(group.users.exists?(user.id)).to eq(false)
        expect(pm_invite.reload).to be_redeemable

        post "/invites/#{pm_invite.invite_key}/sso"
        login_with_sso

        expect(response).to redirect_to("/")
        expect(group.users.exists?(user.id)).to eq(true)
        expect(pm_invite.reload.redeemed_by_user?(user)).to eq(true)
      end

      it "does not restore a removed PM grant when a DiscourseConnect user awaiting approval confirms a password reset" do
        SiteSetting.must_approve_users = true
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        Fabricate(:post, topic: topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)

        login_with_sso_and_invite(pm_invite.invite_key)
        expect(response.status).to eq(403)

        user = User.find_by_email("bob@bob.com")
        expect(user).to be_active
        expect(user.approved).to eq(false)
        expect(user.email_tokens.where(email: user.email, confirmed: true)).to be_empty
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(true)

        topic.topic_allowed_users.where(user_id: user.id).destroy_all

        token =
          user.email_tokens.create!(email: user.email, scope: EmailToken.scopes[:password_reset])
        EmailToken.confirm(token.token, scope: EmailToken.scopes[:password_reset])

        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)
      end

      it "withholds PM access when an account with a retained unverified address later redeems its first invite" do
        SiteSetting.auth_overrides_email = false
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        Fabricate(:post, topic: topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)

        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = pm_invite.email
        sso.username = "sam"
        sso.require_activation = true
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/u/account-created")
        user = User.find_by_email(pm_invite.email)
        expect(user).not_to be_active
        expect(user.invited_user).to be_blank

        sso.nonce = get_sso("/").nonce
        sso.email = "verified@example.com"
        sso.require_activation = false
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/")
        expect(user.reload).to be_active
        expect(user.email).to eq(pm_invite.email)
        expect(user.email_tokens.where(email: user.email, confirmed: true)).to be_empty
        expect(session[:current_user_id]).to eq(user.id)

        server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY] = invite.invite_key
        sso.nonce = get_sso("/").nonce
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/")
        expect(invite.reload).to be_redeemed

        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)
        expect(user.email_tokens.where(email: user.email, confirmed: true)).to be_empty

        delete "/session/#{user.username}.json", xhr: true
        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to be_blank
        UsersController.any_instance.stubs(:honeypot_value).returns(nil)
        UsersController.any_instance.stubs(:challenge_value).returns(nil)
        token = Jobs::CriticalUserEmail.jobs.first["args"].first["email_token"]
        put "/u/activate-account/#{token}.json"
        expect(response.status).to eq(200)
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(200)

        topic.topic_allowed_users.where(user_id: user.id).destroy_all
        delete "/session/#{user.username}.json", xhr: true
        expect(response.status).to eq(200)
        token = user.email_tokens.create!(email: user.email, scope: EmailToken.scopes[:signup])
        put "/u/activate-account/#{token.token}.json"
        expect(response.status).to eq(200)
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)
      end

      it "keeps private PM details out of redirects when SSO has not verified the invited address" do
        SiteSetting.auth_overrides_email = false
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)

        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = pm_invite.email
        sso.username = "sam"
        sso.require_activation = true
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/u/account-created")
        user = User.find_by_email(pm_invite.email)

        sso.nonce = get_sso("/").nonce
        sso.email = "verified@example.com"
        sso.require_activation = false
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/")
        expect(user.reload).to be_active
        expect(user.email_tokens.where(email: user.email, confirmed: true)).to be_empty

        server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY] = pm_invite.invite_key
        sso.nonce = get_sso("/").nonce
        sso.email = pm_invite.email
        sso.require_activation = true
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

        expect(response).to redirect_to("/")
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)
      end

      it "withholds PM access on direct invite redemption by an active account with a retained unverified address" do
        SiteSetting.auth_overrides_email = false
        inviter = Fabricate(:user, trust_level: TrustLevel[2])
        topic = Fabricate(:private_message_topic, user: inviter)
        Fabricate(:post, topic: topic, user: inviter)
        pm_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: inviter)
        TopicInvite.create!(invite: pm_invite, topic: topic)

        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = pm_invite.email
        sso.username = "sam"
        sso.require_activation = true
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/u/account-created")
        user = User.find_by_email(pm_invite.email)

        sso.nonce = get_sso("/").nonce
        sso.email = "verified@example.com"
        sso.require_activation = false
        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
        expect(response).to redirect_to("/")
        expect(user.reload).to be_active
        expect(user.email).to eq(pm_invite.email)
        expect(user.email_tokens.where(email: user.email, confirmed: true)).to be_empty
        expect(session[:current_user_id]).to eq(user.id)

        put "/invites/show/#{invite.invite_key}.json"
        expect(response.status).to eq(404)
        expect(invite.reload).not_to be_redeemed

        SiteSetting.enable_discourse_connect = false
        put "/invites/show/#{invite.invite_key}.json"
        expect(response.status).to eq(200)
        expect(invite.reload).to be_redeemed
        expect(pm_invite.reload).to be_redeemable
        expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(false)

        get "/t/#{topic.id}.json"
        expect(response.status).to eq(404)
      end

      it "creates the user account and redeems the invite but does not approve the user if must_approve_users is enabled" do
        SiteSetting.must_approve_users = true

        login_with_sso_and_invite

        expect(response.status).to eq(403)
        expect(response.body).to include(I18n.t("discourse_connect.account_not_approved"))
        expect(invite.reload.redeemed?).to eq(true)

        user = User.find_by_email("bob@bob.com")
        expect(user.active).to eq(true)
        expect(user.approved).to eq(false)
      end

      it "redirects to the topic associated to the invite" do
        topic_invite = TopicInvite.create!(invite: invite, topic: Fabricate(:topic))
        login_with_sso_and_invite

        expect(response.status).to eq(302)
        expect(response).to redirect_to(topic_invite.topic.relative_url)
      end

      it "does not redirect to the topic associated to the invite when the user cannot see it" do
        topic = Fabricate(:topic, title: "Planning thread for the autumn community meetup")
        TopicInvite.create!(invite: invite, topic: topic)

        topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
        topic.update!(title: "Confidential: venue contract dispute with Harbour Hall")

        login_with_sso_and_invite

        redeemer = User.find_by_email("bob@bob.com")
        expect(redeemer.guardian.can_see?(topic)).to eq(false)

        expect(response.status).to eq(302)
        expect(response.location).not_to include(topic.reload.slug)
        expect(response).to redirect_to("/")
      end

      it "redirects to the topic when the invite's groups give the user access to it" do
        group = Fabricate(:group)
        topic = Fabricate(:topic, category: Fabricate(:private_category, group: group))
        email_invite = Fabricate(:invite, email: "bob@bob.com", invited_by: admin)
        TopicInvite.create!(invite: email_invite, topic: topic)
        InvitedGroup.create!(invite: email_invite, group: group)

        login_with_sso_and_invite(email_invite.invite_key)

        expect(response.status).to eq(302)
        expect(response).to redirect_to(topic.relative_url)
      end

      it "redeems a second invite and redirects the returning user to the group's private topic" do
        login_with_sso_and_invite
        user = User.find_by_email("bob@bob.com")
        expect(invite.users).to include(user)
        sign_out

        group = Fabricate(:group)
        topic = Fabricate(:topic, category: Fabricate(:private_category, group: group))
        second_invite = Fabricate(:invite, email: nil, invited_by: admin)
        second_invite.groups << group
        second_invite.topics << topic

        post "/invites/#{second_invite.invite_key}/sso"
        login_with_sso

        expect(session[:current_user_id]).to eq(user.id)
        aggregate_failures do
          expect(second_invite.users).to include(user)
          expect(group.users).to include(user)
          expect(response).to redirect_to(topic.relative_url)
        end
      end

      it "signs the user in without consuming another use of the same invite link" do
        invite.update!(max_redemptions_allowed: 2)
        login_with_sso_and_invite
        user = User.find_by_email("bob@bob.com")
        expect(invite.reload.redemption_count).to eq(1)
        sign_out

        post "/invites/#{invite.invite_key}/sso"
        login_with_sso

        expect(session[:current_user_id]).to eq(user.id)
        expect(invite.reload.redemption_count).to eq(1)
      end

      it "adds the user to the appropriate invite groups" do
        invited_group = InvitedGroup.create!(invite: invite, group: Fabricate(:group))
        login_with_sso_and_invite

        expect(invite.reload.redeemed?).to eq(true)

        user = User.find_by_email("bob@bob.com")
        expect(GroupUser.exists?(user: user, group: invited_group.group)).to eq(true)
      end

      it "does not activate or log in the account when the provider requires activation" do
        server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY] = invite.invite_key
        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = "bob@bob.com"
        sso.name = "Sam Saffron"
        sso.username = "sam"
        sso.require_activation = true

        get "/session/sso_login",
            params: Rack::Utils.parse_query(sso.payload),
            headers: {
              host: Discourse.current_hostname,
            }

        user = User.find_by_email("bob@bob.com")
        expect(user.active).to eq(false)
        expect(session[:current_user_id]).to eq(nil)
        expect(invite.reload.redeemed?).to eq(false)
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
      end

      it "redeems the invite and logs in an already-active user when the provider requires activation" do
        active_user = Fabricate(:user, email: "bob@bob.com", active: true)
        Fabricate(:single_sign_on_record, user: active_user, external_id: "666")
        invited_group = InvitedGroup.create!(invite: invite, group: Fabricate(:group))

        server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY] = invite.invite_key
        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = "bob@bob.com"
        sso.name = "Sam Saffron"
        sso.username = "sam"
        sso.require_activation = true

        get "/session/sso_login",
            params: Rack::Utils.parse_query(sso.payload),
            headers: {
              host: Discourse.current_hostname,
            }

        expect(response.status).to eq(302)
        expect(invite.reload.redeemed?).to eq(true)
        expect(session[:current_user_id]).to eq(active_user.id)
        expect(GroupUser.exists?(user: active_user, group: invited_group.group)).to eq(true)
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to eq(nil)
      end

      it "does not redeem the invite for an unapproved account when the provider requires activation" do
        SiteSetting.must_approve_users = true
        invited_group = InvitedGroup.create!(invite: invite, group: Fabricate(:group))

        server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY] = invite.invite_key
        sso = get_sso("/")
        sso.external_id = "666"
        sso.email = "bob@bob.com"
        sso.name = "Sam Saffron"
        sso.username = "sam"
        sso.require_activation = true

        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

        expect(response.status).to eq(403)
        expect(invite.reload.redeemed?).to eq(false)

        user = User.find_by_email("bob@bob.com")
        expect(user.active).to eq(false)
        expect(user.invited_user).to be_nil
        expect(GroupUser.exists?(user: user, group: invited_group.group)).to eq(false)
      end
    end

    context "when sso emails are not trusted" do
      context "if you have not activated your account" do
        it "does not log you in" do
          sso = get_sso("/a/")
          sso.external_id = "666"
          sso.email = "bob@bob.com"
          sso.name = "Sam Saffron"
          sso.username = "sam"
          sso.require_activation = true

          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

          logged_on_user = Discourse.current_user_provider.new(request.env).current_user
          expect(logged_on_user).to eq(nil)
        end

        it "sends an activation email" do
          sso = get_sso("/a/")
          sso.external_id = "666"
          sso.email = "bob@bob.com"
          sso.name = "Sam Saffron"
          sso.username = "sam"
          sso.require_activation = true

          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
          expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)
        end
      end

      context "if you have activated your account" do
        it "allows you to log in" do
          sso = get_sso("/hello/world")
          sso.external_id = "997"
          sso.sso_url = "http://somewhere.over.com/sso_login"
          sso.require_activation = true

          user = Fabricate(:user)
          user.create_single_sign_on_record(external_id: "997", last_payload: "")
          user.stubs(:active?).returns(true)

          get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

          logged_on_user = Discourse.current_user_provider.new(request.env).current_user
          expect(user.id).to eq(logged_on_user.id)
        end
      end
    end

    it "allows login to existing account with valid nonce" do
      sso = get_sso("/hello/world")
      sso.external_id = "997"
      sso.sso_url = "http://somewhere.over.com/sso_login"

      user = Fabricate(:user)
      user.create_single_sign_on_record(external_id: "997", last_payload: "")

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

      user.single_sign_on_record.reload
      expect(user.single_sign_on_record.last_payload).to eq(sso.unsigned_payload)

      expect(response).to redirect_to("/hello/world")
      logged_on_user = Discourse.current_user_provider.new(request.env).current_user

      expect(user.id).to eq(logged_on_user.id)

      # nonce is bad now
      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response.status).to eq(419)
    end

    it "associates the nonce with the current session" do
      sso = get_sso("/hello/world")
      sso.external_id = "997"
      sso.sso_url = "http://somewhere.over.com/sso_login"

      user = Fabricate(:user)
      user.create_single_sign_on_record(external_id: "997", last_payload: "")

      # Establish a fresh session
      cookies.to_hash.keys.each { |k| cookies.delete(k) }

      get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers
      expect(response.status).to eq(419)
    end

    context "when sso provider is enabled" do
      before do
        SiteSetting.enable_discourse_connect_provider = true
        SiteSetting.discourse_connect_provider_secrets = %w[
          *|secret,forAll
          *.rainbow|wrongSecretForOverRainbow
          www.random.site|secretForRandomSite
          somewhere.over.rainbow|secretForOverRainbow
        ].join("\n")
      end

      it "doesn't break" do
        sso = get_sso("/hello/world")
        sso.external_id = "997"
        sso.sso_url = "http://somewhere.over.com/sso_login"
        sso.return_sso_url = "http://someurl.com"

        user = Fabricate(:user)
        user.create_single_sign_on_record(external_id: "997", last_payload: "")

        get "/session/sso_login", params: Rack::Utils.parse_query(sso.payload), headers: headers

        user.single_sign_on_record.reload
        expect(user.single_sign_on_record.last_payload).to eq(sso.unsigned_payload)

        expect(response).to redirect_to("/hello/world")
        logged_on_user = Discourse.current_user_provider.new(request.env).current_user

        expect(user.id).to eq(logged_on_user.id)
      end
    end

    it "returns the correct error code for invalid payload" do
      sso = get_sso("/hello/world")
      sso.external_id = "997"
      sso.sso_url = "http://somewhere.over.com/sso_login"

      params = Rack::Utils.parse_query(sso.payload)
      params["sso"] = "#{params["sso"]}%3C"
      params["sig"] = sso.sign(params["sso"])

      get "/session/sso_login", params: params, headers: headers
      expect(response.status).to eq(422)
      expect(response.body).to include(I18n.t("discourse_connect.payload_parse_error"))

      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user).to eq(nil)
    end

    it "returns the correct error code for invalid signature" do
      sso = get_sso("/hello/world")
      sso.external_id = "997"
      sso.sso_url = "http://somewhere.over.com/sso_login"

      correct_params = Rack::Utils.parse_query(sso.payload)
      get "/session/sso_login",
          params: correct_params.merge(sig: "thisisnotthesigyouarelookingfor"),
          headers: headers
      expect(response.status).to eq(422)
      expect(response.body).to include(I18n.t("discourse_connect.signature_error"))
      expect(response.body).not_to include(correct_params["sig"]) # Check we didn't send the real sig back to the client
      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user).to eq(nil)

      correct_params = Rack::Utils.parse_query(sso.payload)
      get "/session/sso_login",
          params: correct_params.merge(sig: "thisisasignaturewith@special!characters"),
          headers: headers
      expect(response.status).to eq(422)
      expect(response.body).not_to include(correct_params["sig"]) # Check we didn't send the real sig back to the client
      logged_on_user = Discourse.current_user_provider.new(request.env).current_user
      expect(logged_on_user).to eq(nil)
    end

    describe "local attribute override from SSO payload" do
      before do
        SiteSetting.email_editable = false
        SiteSetting.auth_overrides_email = true
        SiteSetting.auth_overrides_username = true
        SiteSetting.auth_overrides_name = true

        @user = Fabricate(:user)

        @sso = get_sso("/hello/world")
        @sso.external_id = "997"

        @reversed_username = @user.username.reverse
        @sso.username = @reversed_username
        @sso.email = "#{@reversed_username}@garbage.org"
        @reversed_name = @user.name.reverse
        @sso.name = @reversed_name

        @suggested_username = UserNameSuggester.suggest(@sso.username || @sso.name || @sso.email)
        @suggested_name = User.suggest_name(@sso.name || @sso.username || @sso.email)
        @user.create_single_sign_on_record(external_id: "997", last_payload: "")
      end

      it "stores the external attributes" do
        get "/session/sso_login", params: Rack::Utils.parse_query(@sso.payload), headers: headers
        @user.single_sign_on_record.reload
        expect(@user.single_sign_on_record.external_username).to eq(@sso.username)
        expect(@user.single_sign_on_record.external_email).to eq(@sso.email)
        expect(@user.single_sign_on_record.external_name).to eq(@sso.name)
      end

      it "overrides attributes" do
        get "/session/sso_login", params: Rack::Utils.parse_query(@sso.payload), headers: headers

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user.username).to eq(@suggested_username)
        expect(logged_on_user.email).to eq("#{@reversed_username}@garbage.org")
        expect(logged_on_user.name).to eq(@sso.name)
      end

      it "does not change matching attributes for an existing account" do
        @sso.username = @user.username
        @sso.name = @user.name
        @sso.email = @user.email

        get "/session/sso_login", params: Rack::Utils.parse_query(@sso.payload), headers: headers

        logged_on_user = Discourse.current_user_provider.new(request.env).current_user
        expect(logged_on_user.username).to eq(@user.username)
        expect(logged_on_user.name).to eq(@user.name)
        expect(logged_on_user.email).to eq(@user.email)
      end
    end

    context "when in readonly mode" do
      before { Discourse.enable_readonly_mode }

      it "disallows requests" do
        get "/session/sso_login"

        expect(response.status).to eq(503)
      end
    end
  end

  describe "#sso_provider" do
    let(:headers) { { host: Discourse.current_hostname } }
    let(:logo_fixture) { "http://#{Discourse.current_hostname}/uploads/logo.png" }

    fab!(:user) { Fabricate(:user, password: "myfrogs123ADMIN", active: true, admin: true) }

    before do
      stub_request(:any, %r{#{Discourse.current_hostname}/uploads}).to_return(
        status: 200,
        body: lambda { |request| file_from_fixtures("logo.png") },
      )

      SiteSetting.enable_discourse_connect_provider = true
      SiteSetting.enable_discourse_connect = false
      SiteSetting.enable_local_logins = true
      SiteSetting.discourse_connect_provider_secrets = %w[
        *|secret,forAll
        *.rainbow|wrongSecretForOverRainbow
        www.random.site|secretForRandomSite
        somewhere.over.rainbow|oldSecretForOverRainbow
        somewhere.over.rainbow|secretForOverRainbow
        somewhere.over.rainbow|newSecretForOverRainbow
      ].join("\n")

      @sso = DiscourseConnectProvider.new
      @sso.nonce = "mynonce"
      @sso.return_sso_url = "http://somewhere.over.rainbow/sso"

      @user = user
      group = Fabricate(:group)
      group.add(@user)

      @user.create_user_avatar!
      UserAvatar.import_url_for_user(logo_fixture, @user)
      UserProfile.import_url_for_user(logo_fixture, @user, is_card_background: false)
      UserProfile.import_url_for_user(logo_fixture, @user, is_card_background: true)

      @user.reload
      @user.user_avatar.reload
      @user.user_profile.reload
      EmailToken.update_all(confirmed: true)
    end

    describe "can act as an SSO provider" do
      it "successfully logs in and redirects user to return_sso_url when the user is not logged in" do
        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        expect(response).to redirect_to("/login")

        post "/session.json",
             params: {
               login: @user.username,
               password: "myfrogs123ADMIN",
             },
             xhr: true,
             headers: headers

        location = response.cookies["sso_destination_url"]
        # javascript code will handle redirection of user to return_sso_url
        expect(location).to match(%r{^http://somewhere.over.rainbow/sso})

        payload = location.split("?")[1]
        sso2 = DiscourseConnectProvider.parse(payload)

        expect(sso2.email).to eq(@user.email)
        expect(sso2.name).to eq(@user.name)
        expect(sso2.username).to eq(@user.username)
        expect(sso2.external_id).to eq(@user.id.to_s)
        expect(sso2.admin).to eq(true)
        expect(sso2.moderator).to eq(false)
        expect(sso2.groups).to eq(@user.groups.pluck(:name).join(","))

        expect(sso2.avatar_url.blank?).to_not eq(true)
        expect(sso2.profile_background_url.blank?).to_not eq(true)
        expect(sso2.card_background_url.blank?).to_not eq(true)

        expect(sso2.avatar_url).to start_with(Discourse.base_url)
        expect(sso2.profile_background_url).to start_with(Discourse.base_url)
        expect(sso2.card_background_url).to start_with(Discourse.base_url)
        expect(sso2.confirmed_2fa).to eq(nil)
        expect(sso2.no_2fa_methods).to eq(nil)
      end

      it "correctly logs in for secondary domain secrets" do
        sign_in @user

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("newSecretForOverRainbow"))
        expect(response.status).to eq(302)
        redirect_uri = URI.parse(response.location)
        expect(redirect_uri.host).to eq("somewhere.over.rainbow")
        redirect_query = CGI.parse(redirect_uri.query)
        expected_sig =
          DiscourseConnectBase.sign(redirect_query["sso"][0], "newSecretForOverRainbow")
        expect(redirect_query["sig"][0]).to eq(expected_sig)

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("oldSecretForOverRainbow"))
        expect(response.status).to eq(302)
        redirect_uri = URI.parse(response.location)
        expect(redirect_uri.host).to eq("somewhere.over.rainbow")
        redirect_query = CGI.parse(redirect_uri.query)
        expected_sig =
          DiscourseConnectBase.sign(redirect_query["sso"][0], "oldSecretForOverRainbow")
        expect(redirect_query["sig"][0]).to eq(expected_sig)
      end

      it "fails to log in if secret is wrong" do
        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForRandomSite"))
        expect(response.status).to eq(422)
      end

      it "fails with a nice error message if secret is blank" do
        SiteSetting.discourse_connect_provider_secrets = ""
        sso = DiscourseConnectProvider.new
        sso.nonce = "mynonce"
        sso.return_sso_url = "http://website.without.secret.com/sso"
        get "/session/sso_provider", params: Rack::Utils.parse_query(sso.payload("aasdasdasd"))
        expect(response.status).to eq(400)
        expect(response.body).to eq(I18n.t("discourse_connect.missing_secret"))
      end

      it "returns a 422 if no return_sso_url" do
        SiteSetting.discourse_connect_provider_secrets = "abcdefghij"
        get "/session/sso_provider?sso=asdf&sig=abcdefghij"
        expect(response.status).to eq(422)
      end

      it "returns a 422 if return_sso_url has no host" do
        ["somewhere.over.rainbow/sso", "/sso", "http://somewhere over.rainbow/sso"].each do |url|
          @sso.return_sso_url = url
          get "/session/sso_provider",
              params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))
          expect(response.status).to eq(422)
        end
      end

      it "successfully redirects user to return_sso_url when the user is logged in" do
        sign_in(@user)

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        location = response.header["Location"]
        expect(location).to match(%r{^http://somewhere.over.rainbow/sso})

        payload = location.split("?")[1]
        sso2 = DiscourseConnectProvider.parse(payload)

        expect(sso2.email).to eq(@user.email)
        expect(sso2.name).to eq(@user.name)
        expect(sso2.username).to eq(@user.username)
        expect(sso2.external_id).to eq(@user.id.to_s)
        expect(sso2.admin).to eq(true)
        expect(sso2.moderator).to eq(false)
        expect(sso2.groups).to eq(@user.groups.pluck(:name).join(","))

        expect(sso2.avatar_url.blank?).to_not eq(true)
        expect(sso2.profile_background_url.blank?).to_not eq(true)
        expect(sso2.card_background_url.blank?).to_not eq(true)

        expect(sso2.avatar_url).to start_with(Discourse.base_url)
        expect(sso2.profile_background_url).to start_with(Discourse.base_url)
        expect(sso2.card_background_url).to start_with(Discourse.base_url)
        expect(sso2.confirmed_2fa).to eq(nil)
        expect(sso2.no_2fa_methods).to eq(nil)
      end

      it "does not sign an external login assertion for an anonymous shadow" do
        SiteSetting.allow_anonymous_mode = true
        SiteSetting.anonymous_posting_allowed_groups = Group::AUTO_GROUPS[:trust_level_1].to_s
        sign_in_and_switch_to_anonymous_mode(Fabricate(:user, trust_level: TrustLevel[1]))
        SiteSetting.allow_anonymous_mode = false

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        expect(response.status).to eq(403)
        expect(response.location).to be_nil
      end

      it "does not mint a login assertion for a read-scoped admin API key" do
        scope = ApiKeyScope.new(resource: "global", action: "read")
        api_key = Fabricate(:api_key, user: @user, api_key_scopes: [scope])

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow")),
            headers: {
              "Api-Key" => api_key.key,
              "Api-Username" => @user.username,
            }

        expect(response.status).to eq(403)
        expect(response.location).to be_nil
      end

      it "does not mint a login assertion for a read-scoped user API key" do
        SiteSetting.user_api_key_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
        user_api_key =
          UserApiKey.create!(user_id: @user.id, scopes: [UserApiKeyScope.new(name: "read")])

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow")),
            headers: {
              "User-Api-Key" => user_api_key.key,
            }

        expect(response.status).to eq(403)
        expect(response.location).to be_nil
      end

      it "does not log the user out or clear push subscriptions for a read-scoped user API key" do
        SiteSetting.user_api_key_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
        user_api_key =
          UserApiKey.create!(user_id: @user.id, scopes: [UserApiKeyScope.new(name: "read")])
        Fabricate(:push_subscription, user: @user)
        @sso.logout = true

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow")),
            headers: {
              "User-Api-Key" => user_api_key.key,
            }

        expect(response.status).to eq(403)
        expect(response.location).to be_nil
        expect(@user.push_subscriptions.reload).to be_present
      end

      it "fails with a nice error message if `prompt` parameter has an invalid value" do
        @sso.prompt = "xyzpdq"

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        expect(response.status).to eq(400)
        expect(response.body).to eq(
          I18n.t("discourse_connect.invalid_parameter_value", param: "prompt"),
        )
      end

      it "redirects browser to return_sso_url with auth failure when prompt=none is requested and the user is not logged in" do
        @sso.prompt = "none"

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        location = response.header["Location"]
        expect(location).to match(%r{^http://somewhere.over.rainbow/sso})

        payload = location.split("?")[1]
        sso2 = DiscourseConnectProvider.parse(payload)

        expect(sso2.failed).to eq(true)

        expect(sso2.email).to eq(nil)
        expect(sso2.name).to eq(nil)
        expect(sso2.username).to eq(nil)
        expect(sso2.external_id).to eq(nil)
        expect(sso2.admin).to eq(nil)
        expect(sso2.moderator).to eq(nil)
        expect(sso2.groups).to eq(nil)

        expect(sso2.avatar_url).to eq(nil)
        expect(sso2.profile_background_url).to eq(nil)
        expect(sso2.card_background_url).to eq(nil)
        expect(sso2.confirmed_2fa).to eq(nil)
        expect(sso2.no_2fa_methods).to eq(nil)
      end

      it "handles non local content correctly" do
        setup_s3
        SiteSetting.s3_cdn_url = "http://cdn.com"

        @user.update!(uploaded_avatar: Fabricate(:upload_s3))
        @user.user_profile.update!(
          profile_background_upload: Fabricate(:upload_s3),
          card_background_upload: Fabricate(:upload_s3),
        )

        sign_in(@user)

        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        location = response.header["Location"]
        expect(location).to match(%r{^http://somewhere.over.rainbow/sso})

        payload = location.split("?")[1]
        sso2 = DiscourseConnectProvider.parse(payload)

        expect(sso2.avatar_url).to start_with(SiteSetting.s3_cdn_url)
        expect(sso2.profile_background_url).to start_with(SiteSetting.s3_cdn_url)
        expect(sso2.card_background_url).to start_with(SiteSetting.s3_cdn_url)
      end

      it "successfully logs out and redirects user to return_sso_url when the user is logged in" do
        sign_in(@user)

        @sso.logout = true
        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        location = response.header["Location"]
        expect(location).to match(%r{^http://somewhere.over.rainbow/sso$})

        expect(response.status).to eq(302)
        expect(session[:current_user_id]).to be_blank
        expect(response.cookies["_t"]).to be_blank
      end

      it "clears all push subscriptions on SSO single-logout" do
        sign_in(@user)
        Fabricate(:push_subscription, user: @user)
        Fabricate(:push_subscription, user: @user)

        @sso.logout = true
        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        expect(@user.push_subscriptions.reload).to be_empty
      end

      it "successfully logs out and redirects user to return_sso_url when the user is not logged in" do
        @sso.logout = true
        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

        location = response.header["Location"]
        expect(location).to match(%r{^http://somewhere.over.rainbow/sso$})

        expect(response.status).to eq(302)
        expect(session[:current_user_id]).to be_blank
        expect(response.cookies["_t"]).to be_blank
      end
    end

    describe "can act as a 2FA provider" do
      fab!(:user_totp) { Fabricate(:user_second_factor_totp, user: user) }
      before { @sso.require_2fa = true }

      it "requires the user to confirm 2FA before they are redirected to the SSO return URL" do
        sign_in(user)
        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))
        uri = URI(response.location)
        expect(uri.hostname).to eq(Discourse.current_hostname)
        expect(uri.path).to eq("/session/2fa")
        nonce = uri.query.match(/\Anonce=([A-Za-z0-9]{32})\Z/)[1]
        expect(nonce).to be_present

        # attempt no. 1 to bypass 2fa
        get "/session/sso_provider", params: { second_factor_nonce: nonce }
        expect(response.status).to eq(401)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("second_factor_auth.challenge_not_completed"),
        )

        # attempt no. 2 to bypass 2fa
        get "/session/sso_provider",
            params: { second_factor_nonce: nonce }.merge(
              Rack::Utils.parse_query(@sso.payload("secretForOverRainbow")),
            )
        expect(response.status).to eq(401)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("second_factor_auth.challenge_not_completed"),
        )

        # confirm 2fa
        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_token: ROTP::TOTP.new(user_totp.data).now,
               second_factor_method: UserSecondFactor.methods[:totp],
             }
        expect(response.status).to eq(200)
        expect(response.parsed_body["ok"]).to eq(true)
        expect(response.parsed_body["callback_method"]).to eq("GET")
        expect(response.parsed_body["callback_path"]).to eq("/session/sso_provider")
        expect(response.parsed_body["redirect_url"]).to be_blank

        get "/session/sso_provider", params: { second_factor_nonce: nonce }
        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        redirect_url = response.parsed_body["redirect_url"]
        expect(redirect_url).to start_with("http://somewhere.over.rainbow/sso?sso=")
        sso = DiscourseConnectProvider.parse(URI(redirect_url).query)
        expect(sso.confirmed_2fa).to eq(true)
        expect(sso.no_2fa_methods).to eq(nil)
        expect(sso.username).to eq(user.username)
        expect(sso.email).to eq(user.email)
      end

      it "doesn't accept backup codes" do
        backup_codes = user.generate_backup_codes
        sign_in(user)
        get "/session/sso_provider",
            params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))
        uri = URI(response.location)
        expect(uri.hostname).to eq(Discourse.current_hostname)
        expect(uri.path).to eq("/session/2fa")
        nonce = uri.query.match(/\Anonce=([A-Za-z0-9]{32})\Z/)[1]
        expect(nonce).to be_present

        post "/session/2fa.json",
             params: {
               nonce: nonce,
               second_factor_token: backup_codes.sample,
               second_factor_method: UserSecondFactor.methods[:backup_codes],
             }
        expect(response.status).to eq(403)
        get "/session/sso_provider", params: { second_factor_nonce: nonce }
        expect(response.status).to eq(401)
        expect(response.parsed_body["error"]).to eq(
          I18n.t("second_factor_auth.challenge_not_completed"),
        )
      end

      context "when the user has no 2fa methods" do
        before do
          user_totp.destroy!
          user.reload
        end

        it "returns the signed provider redirect after an email code login" do
          SiteSetting.enable_local_logins_via_code = true
          get "/session/sso_provider",
              params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))
          expect(response).to redirect_to("/login")

          code = EmailLoginCode.generate!(email: user.email).code
          post "/session/login-code/verify.json",
               params: {
                 email: user.email,
                 login_code: code,
               },
               xhr: true

          expect(response.status).to eq(200)
          expect(response.parsed_body["success"]).to eq("OK")
          redirect_url = response.parsed_body["redirect_url"]
          expect(redirect_url).to start_with("#{@sso.return_sso_url}?sso=")
          expect(redirect_url).to eq(response.cookies["sso_destination_url"])
          sso = DiscourseConnectProvider.parse(URI(redirect_url).query)
          expect(sso.external_id).to eq(user.id.to_s)
          expect(sso.no_2fa_methods).to eq(true)
          expect(sso.confirmed_2fa).to be_nil
        end

        it "redirects the user back to the SSO return url and indicates in the payload that they do not have 2fa methods" do
          sign_in(user)
          get "/session/sso_provider",
              params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

          expect(response.status).to eq(302)
          redirect_url = response.location
          expect(redirect_url).to start_with("http://somewhere.over.rainbow/sso?sso=")
          sso = DiscourseConnectProvider.parse(URI(redirect_url).query)
          expect(sso.confirmed_2fa).to eq(nil)
          expect(sso.no_2fa_methods).to eq(true)
          expect(sso.username).to eq(user.username)
          expect(sso.email).to eq(user.email)
        end
      end

      context "when there is no logged in user" do
        it "redirects the user to login first" do
          get "/session/sso_provider",
              params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))
          expect(response.status).to eq(302)
          expect(response.location).to eq("http://#{Discourse.current_hostname}/login")
        end

        it "doesn't make the user confirm 2fa twice if they've just logged in and confirmed 2fa while doing so" do
          get "/session/sso_provider",
              params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

          post "/session.json",
               params: {
                 login: user.username,
                 password: "myfrogs123ADMIN",
                 second_factor_token: ROTP::TOTP.new(user_totp.data).now,
                 second_factor_method: UserSecondFactor.methods[:totp],
               },
               xhr: true,
               headers: headers
          expect(response.status).to eq(200)
          # the backend will take care of actually redirecting the user
          redirect_url = response.cookies["sso_destination_url"]
          expect(redirect_url).to start_with("http://somewhere.over.rainbow/sso?sso=")
          sso = DiscourseConnectProvider.parse(URI(redirect_url).query)
          expect(sso.confirmed_2fa).to eq(true)
          expect(sso.no_2fa_methods).to eq(nil)
          expect(sso.username).to eq(user.username)
          expect(sso.email).to eq(user.email)
        end

        it "doesn't indicate the user has confirmed 2fa after they've logged in if they have no 2fa methods" do
          user_totp.destroy!
          user.reload
          get "/session/sso_provider",
              params: Rack::Utils.parse_query(@sso.payload("secretForOverRainbow"))

          post "/session.json",
               params: {
                 login: user.username,
                 password: "myfrogs123ADMIN",
               },
               xhr: true,
               headers: headers
          redirect_url = response.cookies["sso_destination_url"]
          expect(redirect_url).to start_with("http://somewhere.over.rainbow/sso?sso=")
          sso = DiscourseConnectProvider.parse(URI(redirect_url).query)
          expect(sso.confirmed_2fa).to eq(nil)
          expect(sso.no_2fa_methods).to eq(true)
          expect(sso.username).to eq(user.username)
          expect(sso.email).to eq(user.email)
        end
      end
    end
  end
end
