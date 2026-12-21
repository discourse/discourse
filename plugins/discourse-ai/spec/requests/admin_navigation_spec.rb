# frozen_string_literal: true

RSpec.describe "LLMs & usage in the new admin navigation" do
  fab!(:admin)

  before do
    enable_current_plugin
    SiteSetting.admin_new_navigation = true
  end

  it "puts the settings the Models and Logs pages edit on their tabs, which open those pages" do
    features = AdminFeatureData.as_json(admin.guardian)["adminIa"]["features"]
    tabs = features.find { _1["item"]["id"] == "llms-and-usage" }["tabs"].index_by { _1["id"] }

    expect(tabs.values_at("models", "logs")).to all(include("settingsPage" => true))
    expect(SiteSetting.admin_tab_settings["llms-and-usage/models"]["form"]).to eq(
      %w[ai_default_llm_model],
    )
    expect(SiteSetting.admin_tab_settings["llms-and-usage/logs"]["form"]).to contain_exactly(
      "ai_audit_logs_detailed_retention_days",
      "ai_audit_logs_purge_after_days",
    )
  end
end
