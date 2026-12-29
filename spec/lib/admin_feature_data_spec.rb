# frozen_string_literal: true

RSpec.describe AdminFeatureData do
  let(:plugin) { Plugin::Instance.new(Plugin::Metadata.parse("# name: sample-plugin")) }

  def features_with(declarations)
    plugin.stubs(:admin_features).returns(declarations)
    Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    described_class.as_json.dig("adminIa", "features")
  end

  def ids(features, section)
    features.select { _1["section"] == section }.map { _1["item"]["id"] }
  end

  def plugin_feature(id, **placement)
    { section: "community", item: { id: }, tabs: [{ id: "settings" }], **placement }
  end

  it "places plugins' features after or before an id, following chains, else last" do
    features =
      features_with(
        features: [
          plugin_feature("b", after: "a"),
          plugin_feature("a", after: "categories"),
          plugin_feature("first", before: "categories"),
          plugin_feature("last"),
          plugin_feature("lost", after: "nowhere"),
          { section: "nowhere", item: { id: "unlisted" }, tabs: [] },
        ],
      )

    community = ids(features, "community")
    expect(community.first(4)).to eq(%w[first categories a b])
    expect(community.last(2)).to eq(%w[last lost])
    expect(features.map { _1["item"]["id"] }).not_to include("unlisted")
  end

  it "puts the features a section's `order` lists first, whichever are there" do
    features =
      features_with(
        features: [
          plugin_feature("other", section: "spaces"),
          plugin_feature("policies", section: "spaces"),
          plugin_feature("mine", section: "spaces", after: "events"),
          plugin_feature("solved", section: "spaces"),
          plugin_feature("events", section: "spaces"),
        ],
      )

    expect(ids(features, "spaces")).to eq(%w[events mine solved tags policies other])
  end

  it "adds plugins' own sections after core's, with their features" do
    plugin.stubs(:admin_features).returns(
      sections: [{ id: "polls-manage", icon: "chart-bar" }],
      features: [plugin_feature("polls", section: "polls-manage")],
    )
    Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    admin_ia = described_class.as_json["adminIa"]

    expect(admin_ia["sections"].last).to eq(
      "id" => "polls-manage",
      "icon" => "chart-bar",
      "plugin" => "sample-plugin",
    )
    expect(ids(admin_ia["features"], "polls-manage")).to eq(%w[polls])
  end

  it "puts a plugin without features in the section and tab its settings sit on" do
    plugin.stubs(:admin_features).returns(settings_tab: "composer/formatting")
    Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    admin_ia = described_class.as_json["adminIa"]

    expect(admin_ia["sections"].find { _1["id"] == "writing" }["plugins"]).to eq(["sample-plugin"])
    composer = admin_ia["features"].find { _1["item"]["id"] == "composer" }
    expect(composer["tabs"].find { _1["id"] == "formatting" }["plugins"]).to eq(["sample-plugin"])
  end

  it "puts a plugin whose settings are all Legacy nowhere" do
    plugin.stubs(:admin_features).returns(settings_tab: "composer/formatting")
    Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    SiteSetting.stubs(:plugins).returns(old_setting: "sample-plugin")
    SiteSetting.stubs(:admin_placements).returns(
      old_setting: {
        tab: "composer/formatting",
        level: "legacy",
      },
    )
    admin_ia = described_class.as_json["adminIa"]

    expect(admin_ia["sections"].flat_map { _1["plugins"] || [] }).to be_empty
    expect(
      admin_ia["features"].flat_map { _1["tabs"] || [] }.flat_map { _1["plugins"] || [] },
    ).to be_empty
  end

  it "places plugins' tabs in any feature, core's or a plugin's" do
    features =
      features_with(
        features: [plugin_feature("polls")],
        tabs: [
          { section: "community", item: "composer", after: "formatting", tab: { id: "spoilers" } },
          { section: "spaces", item: "polls", tab: { id: "quizzes", moderator: true } },
          { section: "spaces", item: "missing", tab: { id: "lost" } },
        ],
      )
    by_id = features.index_by { _1["item"]["id"] }

    composer_tabs = by_id["composer"]["tabs"].map { _1["id"] }
    expect(composer_tabs[composer_tabs.index("formatting") + 1]).to eq("spoilers")
    expect(by_id["polls"]["tabs"].map { _1["id"] }).to eq(%w[settings quizzes])
    expect(by_id["polls"]["item"]["moderator"]).to eq(true)
  end

  it "says which core tabs show settings: those settings are placed on, and Advanced" do
    Discourse.stubs(:plugins_sorted_by_name).returns([])
    tabs =
      described_class
        .as_json
        .dig("adminIa", "features")
        .to_h do |feature|
          [feature["item"]["id"], (feature["tabs"] || []).to_h { [_1["id"], _1["hasSettings"]] }]
        end

    expect(tabs["logo"]).to include("logo" => true)
    expect(tabs["about-your-site"]).to include("advanced" => true)
    expect(tabs["users"]).to include("all-users" => false)
  end

  it "says which plugin tabs show settings" do
    SiteSetting.stubs(:admin_tab_settings).returns("polls/settings" => { "common" => ["x"] })
    features =
      features_with(
        features: [
          {
            section: "spaces",
            item: {
              id: "polls",
            },
            tabs: [{ id: "settings" }, { id: "own", settings: ["y"] }, { id: "reports" }],
          },
        ],
      )

    tabs = features.find { _1["item"]["id"] == "polls" }["tabs"]
    expect(tabs.map { _1["hasSettings"] }).to eq([true, true, false])
  end

  it "keeps admin-only redirects from moderators" do
    plugin.stubs(:admin_features).returns(
      redirects: [
        { from: "/admin/features/old", to: "/admin/plugins/sample-plugin", admin_only: true },
      ],
    )
    Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    redirects = ->(user) do
      described_class.as_json(Guardian.new(user)).dig("adminFeatures", "redirects")
    end

    expect(redirects.(Fabricate(:admin)).map { _1["from"] }).to eq(["/admin/features/old"])
    expect(redirects.(Fabricate(:moderator))).to be_empty
  end

  it "builds the navigation once per process, locale and plugins in production, then trims it per user" do
    Rails.env.stubs(:local?).returns(false)
    described_class.instance_variable_set(:@full_json, nil)
    moderator = Guardian.new(Fabricate(:moderator))
    data = described_class.as_json

    expect(described_class.as_json(Guardian.new(Fabricate(:admin)))).to be(data)
    expect(described_class.as_json(moderator)).not_to be(data)
    expect(I18n.with_locale(:fr) { described_class.as_json }).not_to be(data)
    plugin.stubs(:admin_features).returns({})
    Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
    expect(described_class.as_json).not_to be(data)
    expect(data.dig("adminIa", "features", 0, "item", "id")).to be_frozen
    expect(AdminFeatures.core_json.dig("features", 0, "item", "id")).not_to be_frozen
  ensure
    described_class.instance_variable_set(:@full_json, nil)
  end
end
