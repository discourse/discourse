# frozen_string_literal: true

describe "AI settings on admin Advanced tabs" do
  fab!(:admin)

  before do
    enable_current_plugin
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "comes with AI's pages once it's turned on, keeping the settings an AI editor shows off the feature's Advanced tab" do
    SiteSetting.discourse_ai_enabled = false
    PageObjects::Pages::AdminPluginsList.new.visit.toggle_plugin("discourse-ai")
    find(".sidebar-section-link", exact_text: "AI").click
    expect(page).to have_css(".admin-feature-item__tab", text: "Models")

    visit("/admin/features/site/search/advanced")

    expect(page).to have_css(".row.setting[data-setting='ai_ask_ai_external_sources']")
    expect(page).to have_no_css("[data-setting='ai_discover_agent']")

    visit("/admin/features/moderation/spam/advanced")

    expect(page).to have_css(".row.setting[data-setting='ai_spam_detection_max_trust_level']")
    expect(page).to have_no_css("[data-setting='ai_spam_detection_enabled']")
  end
end
