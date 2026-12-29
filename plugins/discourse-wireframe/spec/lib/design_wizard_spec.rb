# frozen_string_literal: true

RSpec.describe DiscourseWireframe::PluginSetup::DesignWizard do
  fab!(:admin)
  fab!(:theme)
  fab!(:category) { Fabricate(:category, position: 0) }

  let(:guardian) { admin.guardian }

  before { SiteSetting.wireframe_enabled = true }

  def installed_design_id
    DiscourseWireframe::BlockLayoutCompanion.companion_id_for(theme.id)
  end

  def apply(id)
    DesignWizard::Layouts.apply(theme:, id:, guardian:)
  end

  def homepage_layout(design_id)
    JSON.parse(
      ThemeField.find_by(theme_id: design_id, name: DiscourseWireframe::Presets::OUTLET).value,
    )[
      "layout"
    ]
  end

  def block_names(entries)
    entries.flat_map { |entry| [entry["block"], *block_names(entry["children"] || [])] }
  end

  describe "offered layouts" do
    it "offers each preset with the layout to preview" do
      option = DesignWizard::Layouts.options.find { |o| o[:id] == "saas" }

      expect(option).to include(
        name: "SaaS",
        outlet: "homepage-blocks",
        editor_url: "/admin/config/customize/layouts",
      )
      expect(option[:layout].first[:block]).to eq("layout")
    end

    it "offers nothing while the plugin is disabled" do
      SiteSetting.wireframe_enabled = false
      expect(DesignWizard::Layouts.options).to be_empty
    end
  end

  describe "installing a preset" do
    it "installs it as a design of the theme and features the site's categories" do
      expect(apply("saas")).to eq(true)

      design_id = installed_design_id
      expect(Theme.find(design_id).name).to eq("SaaS")
      expect(DesignWizard::Layouts.current_id(theme.id)).to eq("saas")

      featured = homepage_layout(design_id).to_json[/"categories":"([^"]*)"/, 1]
      expect(featured.split("|")).to include(category.id.to_s)
    end

    it "reuses the design made from it the first time" do
      apply("saas")
      first_id = installed_design_id
      apply("")

      expect { apply("saas") }.not_to change { DiscourseWireframe::BlockLayoutCompanion.count }
      expect(installed_design_id).to eq(first_id)
    end

    it "turns the theme's layout homepage on" do
      Fabricate(:theme_site_setting_with_service, theme:, name: "custom_homepage", value: false)

      apply("saas")

      expect(SiteSetting.custom_homepage(theme_id: theme.id)).to eq(true)
    end

    it "leaves out blocks from a disabled events plugin" do
      DiscourseWireframe::Presets.stubs(:events_enabled?).returns(false)
      apply("saas")

      expect(block_names(homepage_layout(installed_design_id))).not_to include(
        "events:upcoming-events",
      )
    end
  end

  describe "an admin's own design" do
    fab!(:design) { Fabricate(:theme, component: true, name: "Mine") }

    before do
      DiscourseWireframe::BlockLayoutCompanion.create!(
        parent_theme_id: theme.id,
        component_theme_id: design.id,
      )
      theme.add_relative_theme!(:child, design)
    end

    it "is reported so a revert can put it back" do
      expect(DesignWizard::Layouts.current_id(theme.id)).to eq("design:#{design.id}")
      expect(DesignWizard::Layouts.available?("design:#{design.id}")).to eq(true)
      expect(DesignWizard::Layouts.available?("design:#{design.id + 1000}")).to eq(false)
    end

    it "is removed by a blank layout and installed again by its id" do
      apply("")
      expect(installed_design_id).to be_nil

      apply("design:#{design.id}")
      expect(installed_design_id).to eq(design.id)
    end

    it "doesn't stop the wizard from being offered" do
      expect(DesignWizard::Layouts.theme_ids).to include(design.id)
    end
  end
end
