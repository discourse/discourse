# frozen_string_literal: true

RSpec.describe "AI agents" do
  fab!(:admin)
  fab!(:gpt_4) { Fabricate(:llm_model, name: "gpt-4") }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_add_to_header = true
    toggle_enabled_bots(bots: [gpt_4])
    AiAgent.ensure_users!
    sign_in(admin)
  end

  it "can select and save agent tool options" do
    agent_editor = PageObjects::Pages::AdminAiAgent.new
    visit "/admin/plugins/discourse-ai/ai-agents"
    find(".ai-agent-list-editor__new-button").click

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents/new")

    form = agent_editor.form
    form.field("name").fill_in("Test Agent")
    form.field("description").fill_in("This is a test agent.")
    form.field("system_prompt").fill_in("You are a helpful assistant.")
    agent_editor.select_tool("UpdateArtifact")
    agent_editor.open_tools.configure_tool("UpdateArtifact")
    agent_editor
      .tool_options_form
      .field("toolOptions.UpdateArtifact.update_algorithm")
      .select("full")
    agent_editor.apply_tools
    form.submit

    expect(page).to have_current_path(%r{/admin/plugins/discourse-ai/ai-agents/\d+/edit})

    visit current_path
    agent_editor.open_tools.configure_tool("UpdateArtifact")
    expect(
      agent_editor.tool_options_form.field("toolOptions.UpdateArtifact.update_algorithm"),
    ).to have_value("full")
  end

  it "remembers the last selected agent" do
    visit "/"
    find(".d-header .ai-bot-button").click()
    agent_selector = PageObjects::Components::SelectKit.new(".agent-llm-selector__agent-dropdown")

    id =
      DiscourseAi::AiBot::EntryPoint
        .available_agents(admin)
        .find { |available_agent| available_agent[:allow_personal_messages] }[
        :id
      ]

    expect(agent_selector).to have_selected_value(id)

    agent_selector.expand
    agent_selector.select_row_by_value(-2)

    visit "/"
    find(".d-header .ai-bot-button").click()
    agent_selector = PageObjects::Components::SelectKit.new(".agent-llm-selector__agent-dropdown")
    agent_selector.expand
    expect(agent_selector).to have_selected_value(-2)
  end
end
