# frozen_string_literal: true

RSpec.describe "Automation in the new admin navigation" do
  fab!(:admin)

  before { SiteSetting.admin_new_navigation = true }

  it "has Automations as its one tab, which opens the automations list and holds its settings" do
    features = AdminFeatureData.as_json(admin.guardian)["adminIa"]["features"]
    tabs = features.find { _1["item"]["id"] == "automation" }["tabs"]

    expect(tabs.map { _1["id"] }).to eq(%w[automations])
    expect(tabs.first).to include("settingsPage" => true)
    expect(SiteSetting.admin_tab_settings["automation/automations"]["common"]).to include(
      "discourse_automation_enabled",
    )
  end
end
