# frozen_string_literal: true

RSpec.describe "OmniAuth authenticators" do
  fab!(:user)

  before { OmniAuth.config.test_mode = true }

  after do
    Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:google_oauth2] = nil
    Rails.application.env_config["omniauth.origin"] = nil
    OmniAuth.config.test_mode = false
  end

  describe ".find_authenticator" do
    it "fails if a provider is disabled" do
      SiteSetting.enable_twitter_logins = false

      expect do Users::OmniauthCallbacksController.find_authenticator("twitter") end.to raise_error(
        Discourse::InvalidAccess,
      )
    end

    it "fails for unknown" do
      expect do
        Users::OmniauthCallbacksController.find_authenticator("twitter1")
      end.to raise_error(Discourse::InvalidAccess)
    end

    it "finds an authenticator when enabled" do
      enable_auth_provider(:twitter)

      expect(Users::OmniauthCallbacksController.find_authenticator("twitter")).not_to eq(nil)
    end

    context "with a plugin-contributed auth provider" do
      let :provider do
        provider = Auth::AuthProvider.new
        provider.authenticator =
          Class
            .new(Auth::Authenticator) do
              def name
                "ubuntu"
              end

              def enabled?
                SiteSetting.ubuntu_login_enabled
              end
            end
            .new

        provider
      end

      before { DiscoursePluginRegistry.register_auth_provider(provider) }

      after { DiscoursePluginRegistry.reset! }

      it "finds an authenticator when enabled" do
        SiteSetting.stubs(:ubuntu_login_enabled).returns(true)

        expect(Users::OmniauthCallbacksController.find_authenticator("ubuntu")).to be(
          provider.authenticator,
        )
      end

      it "fails if an authenticator is disabled" do
        SiteSetting.stubs(:ubuntu_login_enabled).returns(false)

        expect { Users::OmniauthCallbacksController.find_authenticator("ubuntu") }.to raise_error(
          Discourse::InvalidAccess,
        )
      end
    end
  end

  describe "with a fake provider" do
    class FakeAuthenticator < Auth::ManagedAuthenticator
      class Strategy
        include OmniAuth::Strategy
        def other_phase
          [418, {}, ["I am a teapot"]]
        end
      end

      def name
        "fake"
      end

      def enabled?
        false
      end

      def register_middleware(omniauth)
        omniauth.provider Strategy, name: :fake
      end
    end

    let(:fake_auth_provider) { Auth::AuthProvider.new(authenticator: FakeAuthenticator.new) }

    before do
      DiscoursePluginRegistry.register_auth_provider(fake_auth_provider)
      OmniAuth.config.test_mode = false
    end

    after { DiscoursePluginRegistry.auth_providers.delete(fake_auth_provider) }

    it "does not run 'other_phase' for disabled auth methods" do
      get "/auth/fake/blah"
      expect(response.status).to eq(404)
    end

    it "does not leak 'other_phase' for disabled auth methods onto other methods" do
      get "/auth/twitter/blah"
      expect(response.status).to eq(404)
    end

    it "challenges and signs in a user returned by a registered plugin authenticator" do
      FakeAuthenticator.any_instance.stubs(:enabled?).returns(true)
      totp = user.create_totp(enabled: true)
      OmniAuth.config.test_mode = true
      OmniAuth.config.mock_auth[:fake] = OmniAuth::AuthHash.new(
        provider: "fake",
        uid: "external-id",
        info: {
          email: user.email,
        },
      )
      Fabricate(:user_associated_account, provider_name: "fake", provider_uid: "external-id", user:)

      get "/auth/fake/callback"
      location = URI(response.location)
      expect(location.path).to eq("/session/2fa")
      nonce = Rack::Utils.parse_query(location.query).fetch("nonce")
      expect(user.user_auth_tokens).to be_empty

      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: totp.totp_object.now,
           },
           xhr: true
      expect(response.status).to eq(200)
      post response.parsed_body.fetch("callback_path"),
           params: {
             second_factor_nonce: nonce,
           },
           xhr: true
      expect(response.status).to eq(200)
      expect(user.user_auth_tokens.sole.authenticated_with_oauth).to eq(true)
    ensure
      OmniAuth.config.mock_auth[:fake] = nil
    end

    it "challenges and signs in when a ManagedAuthenticator matches a user without a UserAssociatedAccount" do
      FakeAuthenticator.any_instance.stubs(:enabled?).returns(true)
      totp = user.create_totp(enabled: true)
      auth_result = Auth::Result.new
      auth_result.user = user
      auth_result.email = user.email
      auth_result.email_valid = true
      auth_result.extra_data = { provider: "fake", uid: "external-no-assoc" }
      FakeAuthenticator.any_instance.stubs(:after_authenticate).returns(auth_result)

      OmniAuth.config.test_mode = true
      OmniAuth.config.mock_auth[:fake] = OmniAuth::AuthHash.new(
        provider: "fake",
        uid: "external-no-assoc",
        info: {
          email: user.email,
        },
      )

      get "/auth/fake/callback"
      location = URI(response.location)
      expect(location.path).to eq("/session/2fa")
      nonce = Rack::Utils.parse_query(location.query).fetch("nonce")
      expect(user.user_associated_accounts).to be_empty
      expect(user.user_auth_tokens).to be_empty

      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: totp.totp_object.now,
           },
           xhr: true
      expect(response.status).to eq(200)

      post response.parsed_body.fetch("callback_path"),
           params: {
             second_factor_nonce: nonce,
           },
           xhr: true
      expect(response.status).to eq(200)
      expect(user.user_auth_tokens.sole.authenticated_with_oauth).to eq(true)
    ensure
      OmniAuth.config.mock_auth[:fake] = nil
    end

    it "runs 'other_phase' for enabled auth methods" do
      FakeAuthenticator.any_instance.stubs(:enabled?).returns(true)
      get "/auth/fake/blah"
      expect(response.status).to eq(418)
    end
  end
end
