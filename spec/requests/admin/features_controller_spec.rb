# frozen_string_literal: true

RSpec.describe Admin::FeaturesController do
  fab!(:admin)
  fab!(:moderator)

  before { sign_in(admin) }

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

    it "says when a switch that is on has lost what it needs" do
      SiteSetting.google_oauth2_client_id = "id"
      SiteSetting.google_oauth2_client_secret = "secret"
      SiteSetting.enable_google_oauth2_logins = true
      SiteSetting.google_oauth2_client_secret = ""

      expect(needs_setup("enable_google_oauth2_logins").keys).to eq(["enable_google_oauth2_logins"])
    end

    it "doesn't register the site with Discourse ID to find out" do
      DiscourseId::Register.expects(:call).never

      expect(needs_setup("enable_discourse_id")).to eq({})
    end

    it "is not found for moderators" do
      sign_in(moderator)
      get "/admin/features/setup.json", params: { settings: ["enable_badges"] }
      expect(response.status).to eq(404)
    end
  end
end
