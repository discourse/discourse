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

  # Temporary, until the app reads the map from the server: the copy in
  # admin-ia.js, admin-ia-sections.js and admin-ia-toggles.js must match.
  describe "the app's copy of the map" do
    def js_const(path, name)
      source = File.read(Rails.root.join("frontend/discourse/admin/lib", path))
      literal = source[/^export const #{name} = (.*?);$/m, 1]
      JSON.parse(literal.gsub(/^(\s*)(\w+):/, '\1"\2":').gsub(/,(\s*[\]}])/, '\1'))
    end

    let(:core) { described_class.core.deep_stringify_keys }
    let(:camelize) { ->(hash) { hash.transform_keys { _1.camelize(:lower) } } }

    it "has the same sections, features and tabs" do
      app =
        js_const("admin-ia.js", "ADMIN_IA_SECTIONS").map do |section|
          section.merge(
            "items" =>
              section["items"].map do |item|
                item.except("currentHref").merge(
                  "tabs" => item["tabs"].map { _1.except("hasSettings") },
                )
              end,
          )
        end

      server =
        core["sections"].map do |section|
          features = core["features"].select { _1["section"] == section["id"] }
          section.merge(
            "items" =>
              features.map do |feature|
                camelize.(feature["item"].except("toggle_setting")).merge(
                  "tabs" =>
                    feature["tabs"].map do
                      camelize.(_1.except("toggle_setting", "requires_setting"))
                    end,
                )
              end,
          )
        end

      expect(server).to eq(app)
    end

    it "has the same groups and hidden features" do
      expect(core["groups"]).to eq(js_const("admin-ia-sections.js", "ADMIN_IA_NAV_GROUPS"))
      expect(core["hidden"]).to eq(js_const("admin-ia-sections.js", "ADMIN_IA_HIDDEN_ITEMS"))
    end

    it "has the same feature switches and tab conditions" do
      toggles = {}
      requires = {}
      core["features"].each do |feature|
        id = feature.dig("item", "id")
        toggles[id] = feature.dig("item", "toggle_setting") if feature.dig("item", "toggle_setting")
        feature["tabs"].each do |tab|
          toggles["#{id}/#{tab["id"]}"] = tab["toggle_setting"] if tab["toggle_setting"]
          requires["#{id}/#{tab["id"]}"] = tab["requires_setting"] if tab["requires_setting"]
        end
      end

      expect(toggles).to eq(js_const("admin-ia-toggles.js", "ADMIN_IA_TOGGLES"))
      registry = File.read(Rails.root.join("frontend/discourse/admin/lib/admin-ia-registry.js"))
      app_requires = registry[/^const TAB_SETTINGS = \{\n(.*?)^\};/m, 1].scan(/"(.+)": "(.+)"/).to_h
      expect(requires).to eq(app_requires)
    end

    it "shows settings on exactly the tabs that have some placed on them" do
      flagged =
        js_const("admin-ia.js", "ADMIN_IA_SECTIONS").flat_map do |section|
          section["items"].flat_map do |item|
            item["tabs"].filter_map { "#{item["id"]}/#{_1["id"]}" if _1["hasSettings"] }
          end
        end
      core_tabs =
        core["features"].flat_map { |f| f["tabs"].map { "#{f.dig("item", "id")}/#{_1["id"]}" } }
      placed =
        SiteSetting.admin_tab_settings.filter_map do |tab, levels|
          tab if core_tabs.include?(tab) && levels.values.any?(&:present?)
        end

      # Without plugins, tabs that only plugins' settings sit on are empty.
      if Discourse.plugins.empty?
        expect(placed - flagged).to be_empty
      else
        expect(placed).to match_array(flagged)
      end
    end
  end
end
