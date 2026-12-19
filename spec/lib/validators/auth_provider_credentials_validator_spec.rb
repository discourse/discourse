# frozen_string_literal: true

RSpec.describe AuthProviderCredentialsValidator do
  subject(:validator) { described_class.new(name: :enable_twitter_logins) }

  describe "#valid_value?" do
    context "when the provider's credentials are configured" do
      before do
        SiteSetting.twitter_consumer_key = "consumer_key"
        SiteSetting.twitter_consumer_secret = "consumer_secret"
      end

      describe "when value is false" do
        it "is valid" do
          expect(validator.valid_value?("f")).to eq(true)
        end
      end

      describe "when value is true" do
        it "is valid" do
          expect(validator.valid_value?("t")).to eq(true)
        end
      end
    end

    context "when the provider's credentials are not configured" do
      before do
        SiteSetting.twitter_consumer_key = ""
        SiteSetting.twitter_consumer_secret = ""
      end

      describe "when value is false" do
        it "is valid" do
          expect(validator.valid_value?("f")).to eq(true)
        end
      end

      describe "when value is true" do
        # parity: login.social.needs-credentials
        it "is not valid" do
          expect(validator.valid_value?("t")).to eq(false)

          expect(validator.error_message).to eq(
            I18n.t(
              "site_settings.errors.auth_provider_credentials_missing",
              settings: "{{setting:twitter_consumer_key}}, {{setting:twitter_consumer_secret}}",
            ),
          )
        end
      end
    end

    context "when only one of the provider's credentials is missing" do
      before do
        SiteSetting.twitter_consumer_key = "consumer_key"
        SiteSetting.twitter_consumer_secret = ""
      end

      # parity: login.social.needs-credentials.names-missing
      it "is not valid, and should only name the missing credential" do
        expect(validator.valid_value?("t")).to eq(false)

        expect(validator.error_message).to eq(
          I18n.t(
            "site_settings.errors.auth_provider_credentials_missing",
            settings: "{{setting:twitter_consumer_secret}}",
          ),
        )
      end
    end

    context "when no authenticator declares the setting" do
      subject(:validator) { described_class.new(name: :enable_local_logins) }

      it "is valid" do
        expect(validator.valid_value?("t")).to eq(true)
      end
    end

    # Every setting default is validated as the specs boot, so turning a
    # provider off must never depend on the authenticator registry.
    it "does not look up authenticators when the setting is being turned off" do
      allow(Discourse).to receive(:authenticators).and_call_original

      expect(validator.valid_value?("f")).to eq(true)
      expect(Discourse).not_to have_received(:authenticators)
    end
  end

  describe "enabling the site setting" do
    it "is allowed once the credentials are set" do
      SiteSetting.twitter_consumer_key = "consumer_key"
      SiteSetting.twitter_consumer_secret = "consumer_secret"

      SiteSetting.enable_twitter_logins = true

      expect(SiteSetting.enable_twitter_logins).to eq(true)
    end

    it "is refused with a linkified error when a credential is missing" do
      SiteSetting.twitter_consumer_key = "consumer_key"
      SiteSetting.twitter_consumer_secret = ""

      expect { SiteSetting.enable_twitter_logins = true }.to raise_error(
        Discourse::InvalidHTMLParameters,
      ) do |error|
        expect(error.message).to include("Twitter consumer secret")
        expect(error.message).not_to include("<a", "{{settings")
        expect(error.html_message).to include(
          'class="site-setting-link"',
          ">Twitter consumer secret</a>",
        )
      end

      expect(SiteSetting.enable_twitter_logins).to eq(false)
    end

    # parity: login.providers.needs-credentials
    it "is refused for every login provider but Discourse ID until its credentials are set" do
      authenticators =
        Discourse.authenticators.select do
          it.enable_setting && it.required_settings.present? &&
            it.enable_setting.to_sym != :enable_discourse_id
        end
      expect(authenticators.map { it.enable_setting.to_sym }).to include(
        :enable_google_oauth2_logins,
        :enable_github_logins,
      )

      authenticators.each do |authenticator|
        authenticator.required_settings.each { SiteSetting.set(it, "") }

        expect { SiteSetting.set(authenticator.enable_setting, true) }.to raise_error(
          Discourse::InvalidHTMLParameters,
        ),
        authenticator.enable_setting.to_s
        expect(SiteSetting.get(authenticator.enable_setting)).to eq(false)
      end
    end

    it "is allowed when the setting is being turned off" do
      SiteSetting.twitter_consumer_key = ""
      SiteSetting.twitter_consumer_secret = ""

      SiteSetting.enable_twitter_logins = false

      expect(SiteSetting.enable_twitter_logins).to eq(false)
    end
  end
end
