# frozen_string_literal: true

# What a plugin writes to get an admin feature, with no core edit: its
# config/admin_features.yml (a feature with a simple form and a purpose-built
# tab, and a redirect), config/settings.yml and its strings
# (spec/fixtures/admin_feature_plugin/discourse-foo).
RSpec.describe AdminFeatureData do
  context "with an example plugin" do
    let(:dir) { Rails.root.join("spec/fixtures/admin_feature_plugin/discourse-foo") }
    let(:plugin) do
      path = dir.join("plugin.rb").to_s
      Plugin::Instance.new(Plugin::Metadata.parse(File.read(path)), path)
    end

    before { Discourse.stubs(:plugins_sorted_by_name).returns([plugin]) }

    it "is placed in its section, with its tabs' forms and pages" do
      data = AdminFeatureData.as_json
      foo = data.dig("adminIa", "features").find { _1["item"]["id"] == "foo" }

      expect(foo["section"]).to eq("community")
      expect(foo["item"]).to include("plugin" => "discourse-foo", "toggleSetting" => "foo_enabled")
      settings, reports = foo["tabs"]
      expect(settings["groups"]).to eq(
        [
          { "id" => "credentials", "settings" => ["foo_api_key"] },
          {
            "id" => "foo_banner",
            "description" => "admin.foo.banner_description",
            "settings" => ["foo_banner_text"],
          },
        ],
      )
      expect(reports).to include(
        "route" => "adminPlugins.show.foo-reports",
        "routeModels" => ["discourse-foo"],
      )
      expect(data.dig("adminFeatures", "redirects")).to include(
        a_hash_including(
          "from" => "/admin/plugins/discourse-foo/settings",
          "to" => "/admin/features/community/foo/settings",
        ),
      )
    end

    it "puts its settings on the tab it names, at common" do
      file = dir.join("config/settings.yml").to_s
      tab = SiteSetting.send(:plugin_settings_tab, file)
      placed = {}
      SiteSettings::YamlLoader
        .new(file)
        .load do |_, name, _, opts|
          placed[name.to_s] = SiteSetting.send(:plugin_admin_placement, opts, tab)
        end

      expect(
        placed
          .slice("foo_api_key", "foo_banner_text")
          .values
          .map { _1.slice(:admin_tab, :admin_level) }
          .uniq,
      ).to eq([{ admin_tab: "foo/settings", admin_level: "common" }])
    end
  end
end
