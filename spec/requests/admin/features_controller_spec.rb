# frozen_string_literal: true

RSpec.describe Admin::FeaturesController do
  fab!(:admin)
  fab!(:moderator)

  before { sign_in(admin) }

  describe "#explore" do
    def features
      get "/admin/features/explore.json"
      response.parsed_body["features"]
    end

    it "lists features that are off or unused in this week's order" do
      expect(features).to be_present
      expect(features).to eq(AdminUnusedFeatures.this_week)
    end

    it "is empty for moderators, who can't switch features on" do
      sign_in(moderator)
      expect(features).to eq([])
    end

    it "is not found for regular users" do
      sign_in(Fabricate(:user))
      get "/admin/features/explore.json"
      expect(response.status).to eq(404)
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
