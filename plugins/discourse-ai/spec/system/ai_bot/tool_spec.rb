# frozen_string_literal: true

describe "AI Tool Management" do
  fab!(:admin)
  let(:page_header) { PageObjects::Components::DPageHeader.new }

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_enabled = true
    sign_in(admin)
  end

  def ensure_can_run_test
    find(".ai-tool-editor__test-button").click

    modal = PageObjects::Modals::AiToolTest.new
    modal.base_currency = "USD"
    modal.target_currency = "EUR"
    modal.amount = "100"

    stub_request(:get, %r{https://open\.er-api\.com/v6/latest/USD}).to_return(
      status: 200,
      body: '{"rates": {"EUR": 0.85}}',
      headers: {
        "Content-Type" => "application/json",
      },
    )
    modal.run_test

    expect(modal).to have_content("exchange_rate")
    expect(modal).to have_content("0.85")

    modal.close
  end

  it "allows admin to create a new AI tool from preset" do
    visit "/admin/plugins/discourse-ai/ai-tools"
    expect(page).to have_content("Tools")

    find(".ai-tool-list-editor__new-button").click

    tool_presets = PageObjects::Components::DMenu.new(find(".ai-tool-list-editor__new-button"))
    tool_presets.option(".btn[data-option='exchange_rate']").click

    form = PageObjects::Components::FormKit.new(".ai-tool-editor")
    expect(form.collection_field("parameters", 0, "required")).to be_checked
    expect(form.collection_field("parameters", 0, "isEnum")).to be_unchecked

    # not allowed to test yet
    expect(page).not_to have_button(".ai-tool-editor__test-button")

    expect(page).not_to have_button(".ai-tool-editor__delete")
    find(".ai-tool-editor__save").click

    expect(page).to have_content(I18n.t("js.discourse_ai.tools.saved"))

    last_tool = AiTool.order("id desc").limit(1).first
    visit "/admin/plugins/discourse-ai/ai-tools/#{last_tool.id}/edit"

    ensure_can_run_test

    expect(form.collection_field("parameters", 0, "required")).to be_checked
    expect(form.collection_field("parameters", 0, "isEnum")).to be_unchecked

    visit "/admin/plugins/discourse-ai/ai-agents/new"

    tool_id = AiTool.order("id desc").limit(1).pluck(:id).first
    agent_editor_page = PageObjects::Pages::AdminAiAgent.new
    agent_editor_page.select_tool("custom-#{tool_id}")
    expect(agent_editor_page).to have_selected_tool(last_tool.name.capitalize)
  end
end
