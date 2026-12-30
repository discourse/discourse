# frozen_string_literal: true

RSpec.describe AdminFeatures do
  # QUnit reads core's map, as served without plugins, from a copy
  # (tests/fixtures/admin-ia.json). Refresh it with UPDATE_ADMIN_IA_FIXTURE=1.
  it "keeps the QUnit fixture in step with config/admin_features.yml" do
    skip("plugins place settings on core's tabs") if Discourse.plugins.present?
    fixture = Rails.root.join("frontend/discourse/tests/fixtures/admin-ia.json")
    Discourse.stubs(:plugins_sorted_by_name).returns([])
    json = AdminFeatureData.as_json["adminIa"].as_json
    File.write(fixture, JSON.pretty_generate(json) + "\n") if ENV["UPDATE_ADMIN_IA_FIXTURE"]

    expect(JSON.parse(File.read(fixture))).to eq(json)
  end

  it "sends core's sections, groups, hidden features and features, camelCased" do
    json = described_class.core_json

    expect(json.keys).to eq(%w[pages sections groups sidebar hidden features redirects])
    expect(json["features"].first).to include("section" => "appearance")
    expect(json["features"].flat_map { _1["tabs"] || [] }.flat_map(&:keys)).to include(
      "routeModels",
    )
  end

  it "reads plugins' files the same way" do
    plugin = Discourse.plugins.find { _1.name == "chat" }
    skip("needs LOAD_PLUGINS=1") if !plugin

    expect(plugin.admin_features[:features].map { _1[:item] }).to include(
      a_hash_including(id: "chat", plugin: "chat"),
    )
  end

  describe ".icon_for_page" do
    it "resolves standalone pages by their declared translation key" do
      expect(described_class.icon_for_page("admin.new_navigation.home.title")).to eq("house")
      expect(described_class.icon_for_page("admin.new_navigation.recent_changes.title")).to eq(
        "list-check",
      )
    end

    it "resolves feature and section icons, ignoring unknown keys" do
      expect(described_class.icon_for_page("admin.new_navigation.registry.items.logo.name")).to eq(
        "image",
      )
      expect(
        described_class.icon_for_page("admin.new_navigation.registry.sections.appearance.name"),
      ).to eq("paintbrush")
      expect(
        described_class.icon_for_page("admin.new_navigation.registry.tabs.logo.missing.name"),
      ).to be_nil
    end

    it "uses the owning feature's icon for a plugin tab" do
      skip("needs LOAD_PLUGINS=1") unless Discourse.plugins_by_name.key?("blog")
      expect(
        described_class.icon_for_page("admin.new_navigation.registry.tabs.themes.blog_themes.name"),
      ).to eq("paintbrush")
    end
  end

  # Main's admin search matched these words (`admin.config.<area>.keywords`)
  # to its sidebar links; the command center matches them to the tab that
  # holds that page now.
  it "gives each of main's admin search keyword lists a tab" do
    areas =
      YAML.safe_load_file(Rails.root.join("config/locales/client.en.yml")).dig(
        "en",
        "admin_js",
        "admin",
        "config",
      )
    keys =
      areas.filter_map do |area, strings|
        "admin.config.#{area}.keywords" if strings.is_a?(Hash) && strings["keywords"]
      end
    tabs =
      [described_class.core, *Discourse.plugins.map(&:admin_features)].flat_map do |declared|
        [*declared[:features]&.flat_map { _1[:tabs] }, *declared[:tabs]&.map { _1[:tab] }]
      end

    expect(keys).to include("admin.config.email.keywords")
    expect(keys - tabs.flat_map { _1[:keywords] || [] }).to be_empty
  end

  # Plugins gave their admin pages keywords in their configuration nav
  # (`keywords:` next to `route:`); the tab with that route carries them now.
  it "gives each plugin page's admin search keywords its tab" do
    nav_keywords =
      Dir[Rails.root.join("plugins/*/assets/javascripts/**/*configuration-nav.js")].flat_map do
        File.read(_1).scan(/route: "([^"]+)",[^{}]*?keywords: "([^"]+)"/)
      end
    tabs =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        declared = YAML.safe_load_file(file)
        [*declared["features"]&.flat_map { _1["tabs"] }, *declared["tabs"]&.map { _1["tab"] }]
      end

    expect(nav_keywords).to include(
      %w[adminPlugins.show.discourse-ai-tools discourse_ai.tools.keywords],
    )
    nav_keywords.each do |route, key|
      tab = tabs.find { _1["route"] == route || _1["covers"]&.include?(route) }
      expect(tab&.dig("keywords")).to include(key), "#{route} lost #{key}"
    end
  end
end
