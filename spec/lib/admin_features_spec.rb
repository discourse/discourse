# frozen_string_literal: true

RSpec.describe AdminFeatures do
  # QUnit reads core's map from a copy (tests/fixtures/admin-ia.json).
  # Refresh it with UPDATE_ADMIN_IA_FIXTURE=1.
  it "keeps the QUnit fixture in step with config/admin_features.yml" do
    fixture = Rails.root.join("frontend/discourse/tests/fixtures/admin-ia.json")
    json = described_class.core_json.as_json
    File.write(fixture, JSON.pretty_generate(json) + "\n") if ENV["UPDATE_ADMIN_IA_FIXTURE"]

    expect(JSON.parse(File.read(fixture))).to eq(json)
  end

  it "sends core's sections, groups, hidden features and features, camelCased" do
    json = described_class.core_json

    expect(json.keys).to eq(%w[sections groups hidden cardToggles features redirects])
    expect(json["features"].first).to include("section" => "appearance")
    expect(json["features"].flat_map { _1["tabs"] }).to include(
      include("id" => "logo", "hasSettings" => true),
    )
  end

  it "reads plugins' files the same way" do
    plugin = Discourse.plugins.find { _1.name == "chat" }
    skip("needs LOAD_PLUGINS=1") if !plugin

    expect(plugin.admin_features[:features].first[:item]).to include(id: "chat")
  end
end
