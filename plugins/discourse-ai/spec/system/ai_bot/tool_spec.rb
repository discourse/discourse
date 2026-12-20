# frozen_string_literal: true

describe "AI Tool Management" do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  it "saves and tests a new AI tool from a preset" do
    visit "/admin/plugins/discourse-ai/ai-tools"
    find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button").click
    tool_presets =
      PageObjects::Components::DMenu.new(
        find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button"),
      )
    tool_presets.option(".btn[data-option='exchange_rate']").click

    click_button "Test script"
    expect(page).to have_content("Save to test your changes.")
    click_button "Setup"
    click_button "Save"
    expect(page).to have_content("Tool saved")
    tool = AiTool.find_by!(tool_name: "exchange_rate")
    visit "/admin/plugins/discourse-ai/ai-tools/#{tool.id}/edit"

    click_button "Test script"
    within ".ai-tool-editor__test" do
      fill_in "base_currency", with: "USD"
      fill_in "target_currency", with: "EUR"
      fill_in "amount", with: "100"

      stub_request(:get, %r{https://open\.er-api\.com/v6/latest/USD}).to_return(
        status: 200,
        body: '{"rates": {"EUR": 0.85}}',
        headers: {
          "Content-Type" => "application/json",
        },
      )
      click_button "Run test"
      expect(page).to have_content("exchange_rate: 0.85")
    end

    click_button "Setup"
    click_button "Manage parameters"
    form = PageObjects::Components::FormKit.new(".ai-tool-parameters-modal")
    expect(form.collection_field("parameters", 0, "required")).to be_checked
    within ".ai-tool-parameters-modal" do
      type_picker = find("select", match: :first)
      expect(type_picker).to have_no_css('option[value="integer"]', visible: :all)
    end
    click_button "Cancel"

    visit "/admin/plugins/discourse-ai/ai-agents/new"
    agent_editor_page = PageObjects::Pages::AdminAiAgent.new
    agent_editor_page.select_tool("custom-#{tool.id}")
    expect(agent_editor_page).to have_selected_tool(tool.name.capitalize)
  end
end
