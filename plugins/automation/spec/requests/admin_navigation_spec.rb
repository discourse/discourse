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

  context "with the plugin's settings page" do
    after { AdminRedirects.reset! }

    before do
      SiteSetting.discourse_automation_enabled = true
      sign_in(admin)
    end

    it "sends it to the Automations tab, which opens the automations list" do
      get "/admin/plugins/automation/settings"

      expect(response.status).to eq(301)
      expect(response.location).to end_with("/admin/features/community/automation/automations")

      get "/admin/plugins/automation"
      expect(response.status).to eq(200)
    end

    it "leaves it while the new admin navigation is off" do
      SiteSetting.admin_new_navigation = false

      get "/admin/plugins/automation/settings"

      expect(response.status).to eq(200)
    end
  end
end
