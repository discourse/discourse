# frozen_string_literal: true

RSpec.describe Admin::FeaturesController do
  fab!(:admin)
  fab!(:moderator)

  def suggestions
    get "/admin/features/explore.json"
    response.parsed_body["suggestions"]
  end

  def kinds = suggestions.map { _1["kind"] }

  before { sign_in(admin) }

  describe "#explore" do
    it "gives moderators no setup or features to switch on" do
      Wizard.stubs(:user_requires_completion?).returns(true)
      sign_in(moderator)
      expect(suggestions).to eq([])
    end

    it "is not found for regular users" do
      sign_in(Fabricate(:user))
      get "/admin/features/explore.json"
      expect(response.status).to eq(404)
    end

    it "suggests the setup wizard while it needs finishing" do
      Wizard.stubs(:user_requires_completion?).returns(true)
      expect(kinds).to include("setup_wizard")
    end

    it "suggests features the site has a use for" do
      SiteSetting.enable_badges = false
      stub_const(AdminFeatureSuggestions, "MIN_NEW_MEMBERS", 1) do
        expect(suggestions).to include(
          include("kind" => "feature", "setting" => "enable_badges", "reason" => "new_members"),
        )
      end
    end

    it "says which suggestions this staff member has seen enough of" do
      freeze_time
      sign_in(moderator)
      5.times { post "/admin/features/explore/seen.json", params: { suggestions: %w[live boards] } }
      post "/admin/features/explore/clicked.json", params: { suggestion: "live" }
      expect(response.status).to eq(200)

      freeze_time(25.hours.from_now)
      get "/admin/features/explore.json"
      expect(response.parsed_body["rotated_out"]).to eq(["boards"])

      sign_in(admin)
      get "/admin/features/explore.json"
      expect(response.parsed_body["rotated_out"]).to eq([])
    end
  end

  describe "#setup" do
    def needs_setup(*settings)
      get "/admin/features/setup.json", params: { settings: }
      response.parsed_body["needs_setup"]
    end

    it "says which switches that are off their own validation won't turn on" do
      SiteSetting.enable_google_oauth2_logins = false
      SiteSetting.enable_badges = false

      reasons = needs_setup("enable_google_oauth2_logins", "enable_badges", "title", "nope")

      expect(reasons.keys).to eq(["enable_google_oauth2_logins"])
      expect(reasons["enable_google_oauth2_logins"]).to include("Google OAuth2 client ID")
    end

    it "is ready once the setting's requirements are met" do
      SiteSetting.google_oauth2_client_id = "id"
      SiteSetting.google_oauth2_client_secret = "secret"

      expect(needs_setup("enable_google_oauth2_logins")).to eq({})
    end

    it "is not found for moderators" do
      sign_in(moderator)
      get "/admin/features/setup.json", params: { settings: ["enable_badges"] }
      expect(response.status).to eq(404)
    end
  end
end
