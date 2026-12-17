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
    it "is not found for moderators" do
      sign_in(moderator)
      get "/admin/features/explore.json"
      expect(response.status).to eq(404)
    end

    it "suggests the setup wizard while it needs finishing" do
      Wizard.stubs(:user_requires_completion?).returns(true)
      expect(kinds).to include("setup_wizard")
    end

    it "suggests Review when items are waiting" do
      expect(kinds).not_to include("review_backlog")

      Fabricate(:reviewable)
      expect(suggestions).to include({ "kind" => "review_backlog", "count" => 1 })
    end

    it "lists terms searched more than once without results this week" do
      2.times { Fabricate(:search_log, term: "kittens") }
      Fabricate(:search_log, term: "puppies")
      2.times { Fabricate(:clicked_search_log, term: "found") }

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

  describe "history" do
    fab!(:other_admin, :admin)

    def visits
      get "/admin/features/history.json"
      response.parsed_body["visits"].map { _1["url"] }
    end

    it "records, lists and clears only the current admin's visits" do
      AdminPageVisit.create!(user: other_admin, url: "/admin/backups", title: "Backups")

      post "/admin/features/history.json", params: { url: "/admin/users", title: "Users" }
      post "/admin/features/history.json", params: { url: "/admin/users", title: "Users" }
      post "/admin/features/history.json", params: { url: "/admin/badges", title: "Badges" }
      expect(visits).to eq(%w[/admin/users /admin/badges])

      delete "/admin/features/history.json"
      expect(visits).to be_empty
      expect(AdminPageVisit.where(user: other_admin).count).to eq(1)
    end

    it "rejects urls outside the admin" do
      post "/admin/features/history.json", params: { url: "https://evil.example/admin", title: "X" }
      expect(response.status).to eq(422)
    end
  end

  describe "favorites" do
    def add(url) = post "/admin/features/favorites.json", params: { url:, title: url, icon: "star" }
    def urls = response.parsed_body["pages"].map { _1["url"] }

    it "adds, reorders and removes favorites" do
      add("/admin/users")
      add("/admin/badges")
      add("/admin/users")
      expect(urls).to eq(%w[/admin/users /admin/badges])

      put "/admin/features/favorites.json", params: { urls: %w[/admin/badges /admin/users] }
      expect(urls).to eq(%w[/admin/badges /admin/users])

      delete "/admin/features/favorites.json", params: { url: "/admin/badges" }
      expect(urls).to eq(%w[/admin/users])
    end

    it "keeps other admins' favorites separate" do
      AdminFavoritePage.create!(user: Fabricate(:admin), url: "/admin/backups", title: "Backups")
      get "/admin/features/favorites.json"
      expect(urls).to be_empty
    end

    it "rejects urls outside the admin and too many favorites" do
      add("//evil.example/admin")
      expect(response.status).to eq(422)

      stub_const(AdminFavoritePage, "MAX_PER_USER", 1) do
        add("/admin/users")
        add("/admin/badges")
      end
      expect(response.status).to eq(422)
    end

    it "is not found for moderators" do
      sign_in(moderator)
      get "/admin/features/favorites.json"
      expect(response.status).to eq(404)
    end
  end
end
