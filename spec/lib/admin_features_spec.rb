# frozen_string_literal: true

RSpec.describe AdminFeatures do
  describe ".core" do
    let(:core) { described_class.core }

    it "loads core's sections, groups, hidden features and features" do
      expect(core.keys).to eq(%i[sections groups hidden features])
      expect(core[:features].first).to include(
        section: "appearance",
        item: include(id: "themes-and-components"),
      )
    end

    it "has unique section, feature and tab ids" do
      ids = ->(list) { list.map { _1[:id] } }

      expect(ids.(core[:sections])).to eq(ids.(core[:sections]).uniq)
      feature_ids = core[:features].map { _1.dig(:item, :id) }
      expect(feature_ids).to eq(feature_ids.uniq)
      core[:features].each do |feature|
        expect(ids.(feature[:tabs])).to eq(ids.(feature[:tabs]).uniq)
      end
    end

    it "places every feature in a section and every group entry on a section" do
      section_ids = core[:sections].map { _1[:id] }

      expect(core[:features].map { _1[:section] }.uniq - section_ids).to be_empty
      expect(core[:groups].flat_map { _1[:entries] }.map { _1[:section] } - section_ids).to be_empty
      expect(core[:hidden] - core[:features].map { _1.dig(:item, :id) }).to be_empty
    end
  end

  # QUnit reads core's map, as an admin gets it, from a copy
  # (tests/fixtures/admin-ia.json). Refresh it with UPDATE_ADMIN_IA_FIXTURE=1
  # and LOAD_PLUGINS=1: which tabs show settings, and which plugins' settings
  # sit in a section, depend on the plugins.
  describe "QUnit's fixture" do
    let(:fixture) { Rails.root.join("frontend/discourse/tests/fixtures/admin-ia.json") }

    def without_plugins(json)
      json.merge(
        "sections" => json["sections"].map { _1.except("plugins") },
        "features" =>
          json["features"].map do |feature|
            feature.merge("tabs" => feature["tabs"].map { _1.except("hasSettings") })
          end,
      )
    end

    it "is core's map as admins get it from AdminFeatureData" do
      json = AdminFeatureData.navigation.as_json
      File.write(fixture, JSON.pretty_generate(json) + "\n") if ENV["UPDATE_ADMIN_IA_FIXTURE"]
      copy = JSON.parse(File.read(fixture))

      if Discourse.plugins.empty?
        expect(without_plugins(copy)).to eq(without_plugins(json))
      else
        expect(copy).to eq(json)
      end
    end
  end
end
