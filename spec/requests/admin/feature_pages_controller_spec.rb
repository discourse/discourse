# frozen_string_literal: true

RSpec.describe Admin::FeaturePagesController do
  fab!(:admin)
  fab!(:moderator)

  before { sign_in(admin) }

  describe "registry" do
    let(:plugin) { Plugin::Instance.new(Plugin::Metadata.parse("# name: sample-plugin")) }

    before do
      plugin.stubs(:admin_features).returns(
        features: [
          {
            section: "community",
            after: "categories",
            item: {
              id: "sample",
              toggle_setting: "chat_enabled",
            },
            tabs: [{ id: "settings" }],
          },
        ],
        tabs: [{ section: "community", item: "composer", tab: { id: "sample-tab" } }],
        redirects: [{ from: "/admin/plugins/sample/old", to: "/admin/features/ai/sample" }],
      )
      Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    end

    it "gives core's map with what plugins declare placed in it, naming the plugin" do
      get "/admin/features/registry.json"

      features = response.parsed_body.dig("adminIa", "features")
      ids = features.select { _1["section"] == "community" }.map { _1["item"]["id"] }
      expect(ids[ids.index("categories") + 1]).to eq("sample")
      expect(features.find { _1["item"]["id"] == "sample" }).to eq(
        "section" => "community",
        "item" => {
          "plugin" => "sample-plugin",
          "id" => "sample",
          "toggleSetting" => "chat_enabled",
        },
        "tabs" => [{ "id" => "settings", "hasSettings" => false }],
      )
      composer = features.find { _1["item"]["id"] == "composer" }
      expect(composer["tabs"].last).to eq(
        "plugin" => "sample-plugin",
        "id" => "sample-tab",
        "hasSettings" => false,
      )
      expect(response.parsed_body["adminFeatures"]).to eq(
        "redirects" => [
          {
            "from" => "/admin/plugins/sample/old",
            "to" => "/admin/features/ai/sample",
            "plugin" => "sample-plugin",
          },
        ],
        "moderatorOverviews" => ["problem-checks"],
      )
      expect(
        response.parsed_body.dig("adminTabSettings", "about-your-site/community", "common"),
      ).to include("title")
    end

    it "gives moderators only the features and tabs they can use" do
      sign_in(moderator)
      get "/admin/features/registry.json"

      features = response.parsed_body.dig("adminIa", "features").index_by { _1["item"]["id"] }
      expect(features.keys).to include("review", "problem-checks")
      expect(features.keys).not_to include("backups", "themes")
      expect(features["review"]["tabs"].map { _1["id"] }).to eq(%w[queue])
      expect(features["problem-checks"]["tabs"].map { _1["id"] }).to eq(%w[problems overview])
      expect(features.keys).not_to include("sample")
    end

    it "is for moderators too, not for other users" do
      sign_in(moderator)
      get "/admin/features/registry.json"
      expect(response.status).to eq(200)

      sign_in(Fabricate(:user))
      get "/admin/features/registry.json"
      expect(response.status).to eq(404)
    end

    it "comes with an admin page's first load, not with other pages" do
      preloaded = ->(path) do
        get path
        JSON.parse(Nokogiri.HTML5(response.body).at_css("#data-preloaded").text)
      end

      expect(preloaded.call("/admin/features").keys).to include(
        "adminIa",
        "adminFeatures",
        "adminTabSettings",
      )
      expect(preloaded.call("/latest").keys).not_to include("adminIa", "adminFeatures")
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
    # Its page is a favorite to start with too, when it's on.
    before { Discourse.plugins_by_name["discourse-workflows"]&.stubs(enabled?: false) }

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

    it "starts admins with Dashboard and Review, once" do
      seeds = %w[/admin/features/dashboard/highlights /admin/features/review/queue]
      get "/admin/features/favorites.json"
      expect(urls).to eq(seeds)
      expect(response.parsed_body["pages"].first["title"]).to eq("Dashboard")

      delete "/admin/features/favorites.json", params: { url: seeds.first }
      get "/admin/features/favorites.json"
      expect(urls).to eq(seeds.drop(1))
    end

    it "moves admins seeded before onto the new seeds once, keeping their own favorites" do
      admin.upsert_custom_fields(AdminFavoritePage::SEEDED_CUSTOM_FIELD => true)
      %w[
        /admin/features/review/queue
        /admin/features/users
        /admin/backups
      ].each_with_index do |url, i|
        AdminFavoritePage.create!(user: admin, url:, title: url, position: i + 1)
      end

      get "/admin/features/favorites.json"
      expect(urls).to eq(
        %w[/admin/features/review/queue /admin/backups /admin/features/dashboard/highlights],
      )

      add("/admin/features/users")
      get "/admin/features/favorites.json"
      expect(urls).to include("/admin/features/users")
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

  it "leaves out a plugin's pages while it's off, but not its settings" do
    plugin = Plugin::Instance.new(Plugin::Metadata.parse("# name: discourse-sample"))
    plugins = Discourse.plugins_by_name.merge("discourse-sample" => plugin)
    Discourse.stubs(:plugins_by_name).returns(plugins)
    settings = "/admin/plugins/discourse-sample/settings"
    pages = %w[/admin/plugins/discourse-sample/list?page=2 /admin/plugins/sample/list] << settings
    %w[favorites history].each do |list|
      pages.each { post "/admin/features/#{list}.json", params: { url: _1, title: "Sample" } }
    end
    listed = -> do
      get "/admin/features/history.json"
      visits = response.parsed_body["visits"]
      get "/admin/features/favorites.json"
      (visits + response.parsed_body["pages"]).map { _1["url"] }.grep(/sample/).tally
    end

    plugin.stubs(:enabled?).returns(false)
    expect(listed.call).to eq(settings => 2)

    plugin.stubs(:enabled?).returns(true)
    expect(listed.call).to eq(pages.index_with(2))
  end

  it "is not found for regular users" do
    sign_in(Fabricate(:user))
    get "/admin/features/history.json"
    expect(response.status).to eq(404)
  end
end
