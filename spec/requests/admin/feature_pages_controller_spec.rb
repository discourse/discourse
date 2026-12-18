# frozen_string_literal: true

RSpec.describe Admin::FeaturePagesController do
  fab!(:admin)
  fab!(:moderator)

  before { sign_in(admin) }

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

    it "gives moderators their own, minus pages only admins can open" do
      sign_in(moderator)
      AdminPageVisit.create!(user: moderator, url: "/admin/backups", title: "Backups")
      post "/admin/features/history.json",
           params: {
             url: "/admin/logs/staff_action_logs?filters=x",
             title: "Logs",
           }

      expect(visits).to eq(%w[/admin/logs/staff_action_logs?filters=x])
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
      expect(urls).not_to include("/admin/backups")
    end

    it "starts admins with Review, Users and Groups, once" do
      seeds = %w[
        /admin/features/moderation/review
        /admin/features/members/users
        /admin/features/members/groups
      ]
      get "/admin/features/favorites.json"
      expect(urls).to eq(seeds)
      expect(response.parsed_body["pages"].first["title"]).to eq("Review")

      delete "/admin/features/favorites.json", params: { url: seeds.first }
      get "/admin/features/favorites.json"
      expect(urls).to eq(seeds.drop(1))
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

    it "gives moderators their own, minus pages only admins can open" do
      sign_in(moderator)
      add("/admin/users/list/active")
      AdminFavoritePage.create!(user: moderator, url: "/admin/customize/themes", title: "Themes")

      get "/admin/features/favorites.json"
      expect(urls).to eq(%w[/admin/users/list/active])
      expect(moderator.custom_fields[AdminFavoritePage::SEEDED_CUSTOM_FIELD]).to be_nil
    end
  end

  it "is not found for regular users" do
    sign_in(Fabricate(:user))
    get "/admin/features/history.json"
    expect(response.status).to eq(404)
  end
end
