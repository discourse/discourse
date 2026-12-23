# frozen_string_literal: true

RSpec.describe Admin::FeaturePagesController do
  fab!(:admin)
  fab!(:moderator)

  describe "#index" do
    fab!(:user)

    let(:pages) do
      %w[
        /admin/all-settings
        /admin/explore
        /admin/history
        /admin/recent-changes
        /admin/features
        /admin/features/members
        /admin/features/members/users
        /admin/features/members/users/all-users
        /admin/features/members/users/all-users/1/some.one
      ]
    end

    def statuses(viewer)
      viewer ? sign_in(viewer) : sign_out
      pages.index_with do |path|
        get path
        response.status
      end
    end

    context "when the new admin navigation is on" do
      before { SiteSetting.admin_new_navigation = true }

      it "serves the pages to staff only" do
        expect(statuses(admin)).to eq(pages.index_with(200))
        expect(statuses(moderator)).to eq(pages.index_with(200))
        expect(statuses(user)).to eq(pages.index_with(404))
        expect(statuses(nil)).to eq(pages.index_with(404))
      end

      it "doesn't serve them as JSON" do
        sign_in(admin)

        get "/admin/features/members/users.json"

        expect(response.status).to eq(404)
      end
    end

    context "when the new admin navigation is off" do
      it "doesn't serve them, even to admins" do
        expect(statuses(admin)).to eq(pages.index_with(404))
        expect(statuses(moderator)).to eq(pages.index_with(404))
      end

      it "still follows a permalink for the path" do
        Permalink.create!(url: "/admin/features/members", external_url: "https://example.com/m")
        Permalink.create!(url: "/admin/recent-changes", external_url: "https://example.com/r")
        sign_in(admin)

        get "/admin/features/members"
        expect(response).to redirect_to("https://example.com/m")

        get "/admin/recent-changes"
        expect(response).to redirect_to("https://example.com/r")
      end
    end
  end

  describe "#registry" do
    let(:plugin) { Plugin::Instance.new(Plugin::Metadata.parse("# name: sample-plugin")) }

    before do
      plugin.stubs(:admin_features).returns(
        features: [
          { section: "talk-together", item: { id: "chat", toggle_setting: "chat_enabled" } },
        ],
        tabs: [{ section: "writing", item: "composer", tab: { id: "polls" } }],
        redirects: [{ from: "/admin/plugins/sample/old", to: "/admin/plugins/sample/new" }],
      )
      Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    end

    context "when the new admin navigation is on" do
      before { SiteSetting.admin_new_navigation = true }

      it "gives the admin navigation's map with plugins' features and tabs placed, plugins' redirects, and the Overviews moderators see" do
        sign_in(admin)

        get "/admin/features/registry.json"

        expect(response.status).to eq(200)
        admin_ia = response.parsed_body["adminIa"]
        expect(admin_ia.keys).to contain_exactly(
          "sections",
          "groups",
          "hidden",
          "features",
          "redirects",
        )
        expect(admin_ia["features"].last).to eq(
          "section" => "talk-together",
          "item" => {
            "plugin" => "sample-plugin",
            "id" => "chat",
            "toggleSetting" => "chat_enabled",
          },
          "tabs" => [],
        )
        composer = admin_ia["features"].find { _1.dig("item", "id") == "composer" }
        expect(composer["tabs"].last).to include("plugin" => "sample-plugin", "id" => "polls")
        expect(admin_ia["redirects"]).to include(
          include("from" => "/admin/site_settings", "to" => "/admin/all-settings"),
        )
        expect(response.parsed_body["adminFeatures"]).to eq(
          "redirects" => [
            {
              "from" => "/admin/plugins/sample/old",
              "to" => "/admin/plugins/sample/new",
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

        expect(response.status).to eq(200)
        expect(response.parsed_body.keys).to contain_exactly(
          "adminIa",
          "adminFeatures",
          "adminTabSettings",
        )
        features = response.parsed_body.dig("adminIa", "features")
        ids = features.map { _1.dig("item", "id") }
        expect(ids).to include("review", "users", "problem-checks")
        expect(ids).not_to include("themes-and-components", "chat", "composer")
        expect(features.map { _1["item"] }).to all(include("moderator" => true))
        users = features.find { _1.dig("item", "id") == "users" }
        expect(users["tabs"]).to all(include("moderator" => true))
        problem_checks = features.find { _1.dig("item", "id") == "problem-checks" }
        expect(problem_checks["tabs"].map { _1["id"] }).to eq(%w[overview problems])
      end

      it "is not for other users" do
        sign_in(Fabricate(:user))

        get "/admin/features/registry.json"

        expect(response.status).to eq(404)
      end

      it "is not for anonymous users" do
        get "/admin/features/registry.json"

        expect(response.status).to eq(404)
      end
    end

    context "when the new admin navigation is off" do
      it "is not found, even for admins" do
        sign_in(admin)

        get "/admin/features/registry.json"

        expect(response.status).to eq(404)
      end
    end

    it "isn't preloaded on every page" do
      SiteSetting.admin_new_navigation = true
      preloader =
        ApplicationLayoutPreloader.new(
          guardian: admin.guardian,
          theme_id: nil,
          theme_target: :desktop,
          login_method: nil,
        )

      expect(preloader.preloaded_data.keys).not_to include("adminFeatures", "adminTabSettings")
    end
  end

  describe "#setup" do
    fab!(:user)

    def needs_setup(viewer, *settings)
      viewer ? sign_in(viewer) : sign_out
      get "/admin/features/setup.json", params: { settings: }
      response.status == 200 ? response.parsed_body["needs_setup"] : response.status
    end

    context "when the new admin navigation is on" do
      before { SiteSetting.admin_new_navigation = true }

      it "says which switches that are off their own validation won't turn on" do
        SiteSetting.enable_badges = false

        reasons =
          needs_setup(admin, "enable_google_oauth2_logins", "enable_badges", "title", "nope")

        expect(reasons.keys).to eq(["enable_google_oauth2_logins"])
        expect(reasons["enable_google_oauth2_logins"]).to include("Google OAuth2 client ID")
      end

      it "is ready once the setting's requirements are met" do
        SiteSetting.google_oauth2_client_id = "id"
        SiteSetting.google_oauth2_client_secret = "secret"

        expect(needs_setup(admin, "enable_google_oauth2_logins")).to eq({})
      end

      it "is for admins only" do
        expect(needs_setup(moderator, "enable_google_oauth2_logins")).to eq(404)
        expect(needs_setup(user, "enable_google_oauth2_logins")).to eq(404)
        expect(needs_setup(nil, "enable_google_oauth2_logins")).to eq(404)
      end
    end

    context "when the new admin navigation is off" do
      it "is not found for anyone" do
        [admin, moderator, user, nil].each do |viewer|
          expect(needs_setup(viewer, "enable_google_oauth2_logins")).to eq(404)
        end
      end
    end
  end

  describe "#explore" do
    fab!(:user)

    def suggestions(viewer)
      viewer ? sign_in(viewer) : sign_out
      get "/admin/features/explore.json"
      response.status == 200 ? response.parsed_body["suggestions"] : response.status
    end

    context "when the new admin navigation is on" do
      before do
        SiteSetting.admin_new_navigation = true
        Wizard.stubs(:user_requires_completion?).returns(true)
        SiteSetting.enable_badges = false
        2.times { Fabricate(:search_log, term: "kittens") }
        Fabricate(:search_log, term: "once")
      end

      it "suggests the wizard, searches without results and features that are off to admins" do
        expect(suggestions(admin)).to include(
          { "kind" => "setup_wizard" },
          { "kind" => "searches_without_results", "terms" => ["kittens"] },
          { "kind" => "feature_off", "setting" => "enable_badges" },
        )
      end

      it "leaves out the admin's own searches" do
        SearchLog.update_all(user_id: admin.id)

        expect(suggestions(admin).map { _1["kind"] }).not_to include("searches_without_results")
      end

      it "gives moderators only searches without results" do
        expect(suggestions(moderator)).to eq(
          [{ "kind" => "searches_without_results", "terms" => ["kittens"] }],
        )
      end

      it "is not found for users and anonymous" do
        expect(suggestions(user)).to eq(404)
        expect(suggestions(nil)).to eq(404)
      end
    end

    context "when the new admin navigation is off" do
      it "is not found for anyone" do
        [admin, moderator, user, nil].each { |viewer| expect(suggestions(viewer)).to eq(404) }
      end
    end
  end

  describe "history and favorites" do
    fab!(:user)

    let(:requests) do
      {
        "GET history" => -> { get "/admin/features/history.json" },
        "POST history" => -> do
          post "/admin/features/history.json", params: { url: "/admin/users", title: "Users" }
        end,
        "DELETE history" => -> { delete "/admin/features/history.json" },
        "GET favorites" => -> { get "/admin/features/favorites.json" },
        "POST favorites" => -> do
          post "/admin/features/favorites.json", params: { url: "/admin/users", title: "Users" }
        end,
        "PUT favorites" => -> do
          put "/admin/features/favorites.json", params: { urls: %w[/admin/users] }
        end,
        "DELETE favorites" => -> do
          delete "/admin/features/favorites.json", params: { url: "/admin/users" }
        end,
      }
    end

    def statuses(viewer)
      viewer ? sign_in(viewer) : sign_out
      requests.transform_values do |request|
        instance_exec(&request)
        response.status
      end
    end

    context "when the new admin navigation is on" do
      before { SiteSetting.admin_new_navigation = true }

      it "serves staff only" do
        expect(statuses(admin)).to eq(requests.transform_values { 200 })
        expect(statuses(moderator)).to eq(requests.transform_values { 200 })
        expect(statuses(user)).to eq(requests.transform_values { 404 })
        expect(statuses(nil)).to eq(requests.transform_values { 404 })
      end
    end

    context "when the new admin navigation is off" do
      it "is not found, even for staff, and stores nothing" do
        expect(statuses(admin)).to eq(requests.transform_values { 404 })
        expect(statuses(moderator)).to eq(requests.transform_values { 404 })
        expect(AdminPageVisit.count).to eq(0)
        expect(AdminFavoritePage.count).to eq(0)
      end
    end
  end

  describe "#history" do
    fab!(:other_admin, :admin)

    before do
      SiteSetting.admin_new_navigation = true
      sign_in(admin)
    end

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

  describe "#favorites" do
    before do
      SiteSetting.admin_new_navigation = true
      sign_in(admin)
    end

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
end
