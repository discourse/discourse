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
    it "gives moderators only searches without results" do
      Wizard.stubs(:user_requires_completion?).returns(true)
      SiteSetting.enable_badges = false
      2.times { Fabricate(:search_log, term: "kittens") }
      sign_in(moderator)

      get "/admin/features/explore.json"

      expect(response.parsed_body).to eq(
        "suggestions" => [{ "kind" => "searches_without_results", "terms" => ["kittens"] }],
      )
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

    it "includes the version check for the update notice" do
      get "/admin/features/explore.json"
      expect(response.parsed_body["version"]).to include(
        "installed_version" => Discourse::VERSION::STRING,
      )
    end

    it "lists terms searched more than once without results this week" do
      2.times { Fabricate(:search_log, term: "kittens") }
      Fabricate(:search_log, term: "puppies")
      2.times { Fabricate(:clicked_search_log, term: "found") }
      2.times { Fabricate(:search_log, term: "mine", user: admin) }

      expect(suggestions).to include(
        { "kind" => "searches_without_results", "terms" => ["kittens"] },
      )
    end

    it "suggests popular features that are off" do
      SiteSetting.enable_badges = false
      expect(suggestions).to include({ "kind" => "feature_off", "setting" => "enable_badges" })

      SiteSetting.enable_badges = true
      expect(suggestions).not_to include({ "kind" => "feature_off", "setting" => "enable_badges" })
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
