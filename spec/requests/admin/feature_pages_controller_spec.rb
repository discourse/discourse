# frozen_string_literal: true

RSpec.describe Admin::FeaturePagesController do
  fab!(:admin)
  fab!(:moderator)

  describe "#index" do
    fab!(:user)

    let(:pages) do
      %w[
        /admin/all-settings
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
        sign_in(admin)

        get "/admin/features/members"

        expect(response).to redirect_to("https://example.com/m")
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

      it "gives what plugins declare, camelCased (redirects as declared), naming the plugin" do
        sign_in(admin)

        get "/admin/features/registry.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["adminFeatures"]).to eq(
          "features" => [
            {
              "section" => "talk-together",
              "item" => {
                "plugin" => "sample-plugin",
                "id" => "chat",
                "toggleSetting" => "chat_enabled",
              },
            },
          ],
          "tabs" => [
            {
              "section" => "writing",
              "item" => "composer",
              "tab" => {
                "plugin" => "sample-plugin",
                "id" => "polls",
              },
            },
          ],
          "redirects" => [
            {
              "from" => "/admin/plugins/sample/old",
              "to" => "/admin/plugins/sample/new",
              "plugin" => "sample-plugin",
            },
          ],
        )
        expect(
          response.parsed_body.dig("adminTabSettings", "about-your-site/general", "common"),
        ).to include("title")
      end

      it "is for moderators too" do
        sign_in(moderator)

        get "/admin/features/registry.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.keys).to contain_exactly("adminFeatures", "adminTabSettings")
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
end
