# frozen_string_literal: true

RSpec.describe "Admin AI agent configuration" do
  fab!(:admin)
  let(:page_header) { PageObjects::Components::DPageHeader.new }
  let(:form) { PageObjects::Components::FormKit.new("form") }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:agent_editor_page) { PageObjects::Pages::AdminAiAgent.new }

  include_context "with AI bot enabled"

  before { sign_in(admin) }

  it "shows the feature's breadcrumbs on an agent's page in the new admin navigation" do
    SiteSetting.admin_new_navigation = true
    agent_editor_page.visit_edit(Fabricate(:ai_agent))

    expect(page).to have_css(".admin-detail-page__breadcrumbs .d-breadcrumbs__item")
    expect(all(".admin-detail-page__breadcrumbs .d-breadcrumbs__item").map(&:text)).to eq(
      %w[Admin AI Bot Agents],
    )
  end

  it "shows no feature breadcrumbs on an agent's page while the new admin navigation is off" do
    agent_editor_page.visit_edit(Fabricate(:ai_agent))

    expect(page).to have_css(".ai-agent-editor")
    expect(page).to have_no_css(".admin-detail-page__breadcrumbs")
  end

  it "shows the post illustrator's automatic tools instead of a stored selection" do
    image_tool =
      Fabricate(
        :ai_tool,
        name: "Image generator",
        parameters: [{ name: "prompt", type: "string", description: "Prompt" }],
        script: "function invoke() { upload.create(); chain.setCustomRaw(); }",
      )
    illustrator_id = DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::PostIllustrator]

    visit "/admin/plugins/discourse-ai/ai-agents/#{illustrator_id}/edit"

    expect(page).to have_css(".ai-automatic-image-tools")
    expect(page).to have_link(
      image_tool.name,
      href: "/admin/plugins/discourse-ai/ai-tools/#{image_tool.id}/edit",
    )
    expect(form).to have_no_field_with_name("tools")
  end

  it "hides tools that are turned off on the site, but keeps them on agents that use them" do
    allow(DiscourseMcp::Tools::SourceSupport).to receive(:available?).and_return(false)

    agent_editor_page.visit_edit(Fabricate(:ai_agent, tools: []))
    agent_editor_page.open_tools
    expect(agent_editor_page).to have_catalog_tool("ListReports")
    expect(agent_editor_page).to have_no_catalog_tool("GetSourceVersion")

    agent_editor_page.visit_edit(Fabricate(:ai_agent, tools: ["GetSourceVersion"]))
    expect(agent_editor_page).to have_unavailable_tool_count(1)
    agent_editor_page.open_tools
    expect(agent_editor_page).to have_catalog_tool("GetSourceVersion")
    expect(agent_editor_page).to have_unavailable_tool_reason
    agent_editor_page.show_selected_tools
    expect(agent_editor_page).to have_no_force_option("GetSourceVersion")
  end

  it "shows a saved tool that is missing from the catalog as unavailable" do
    disabled_tool = Fabricate(:ai_tool, enabled: false)

    agent_editor_page.visit_edit(Fabricate(:ai_agent, tools: ["custom-#{disabled_tool.id}"]))

    expect(agent_editor_page).to have_unavailable_tool_count(1)
  end

  it "lets admins require uploaded document search on every reply" do
    agent = Fabricate(:ai_agent)
    agent_editor_page.visit_edit(agent)
    agent_editor_page.select_tool("SearchUploadedDocuments")
    agent_editor_page.select_forced_tools("SearchUploadedDocuments", strategy: -1)
    form.submit

    expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))
    agent_editor_page.visit_edit(agent)

    expect(agent_editor_page).to have_forced_tool("Search Uploaded Documents")
    expect(agent_editor_page).to have_forced_tool_strategy("Apply to all replies")

    agent_editor_page.deselect_tool("SearchUploadedDocuments")
    expect(agent_editor_page).to have_no_forced_tools
    form.submit
    expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))
    agent_editor_page.visit_edit(agent)
    expect(agent_editor_page).to have_no_forced_tools
  end

  context "with the new select controls" do
    with_select_controls(true)

    fab!(:group) { Fabricate(:group, name: "researchers") }

    it "saves the picked allowed groups" do
      agent = Fabricate(:ai_agent, allowed_group_ids: [])
      agent_editor_page.visit_edit(agent)

      groups = PageObjects::Components::UiKit::DSelect.at("#control-allowed_group_ids .d-select")
      groups.search("research")
      groups.select_by_name("researchers")
      groups.close
      form.submit

      expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))
      expect(agent.reload.allowed_group_ids).to eq([group.id])
    end
  end

  # parity: plugin-ai.agents.new
  it "allows creation of a agent" do
    visit "/admin/plugins/discourse-ai/ai-agents"

    expect(page_header).to be_visible

    find(".ai-agent-list-editor__new-button").click()

    expect(page_header).to be_hidden

    form.field("name").fill_in("Test Agent")
    form.field("description").fill_in("I am a test agent")
    form.field("system_prompt").fill_in("You are a helpful bot")

    agent_editor_page.select_tools("Read", "ListCategories")
    expect(agent_editor_page).to have_selected_tool("Categories")

    agent_editor_page.select_forced_tools("ListCategories", "Read", strategy: 1)

    form.submit

    expect(page).not_to have_current_path("/admin/plugins/discourse-ai/ai-agents/new")

    agent_id = page.current_path.split("/")[-2].to_i

    agent = AiAgent.find(agent_id)
    expect(agent.name).to eq("Test Agent")
    expect(agent.description).to eq("I am a test agent")
    expect(agent.system_prompt).to eq("You are a helpful bot")
    expect(agent.forced_tool_count).to eq(1)

    expected_tools = [
      ["Read", { "read_private" => nil }, true],
      ["ListCategories", { "read_private" => nil }, true],
    ]
    expect(agent.tools).to contain_exactly(*expected_tools)

    # lets also test upgrades here... particularly one options was deleted and another added
    # this ensurse that we can still edit the tool correctly and all options are present
    agent.update!(tools: [["Read", { "got_deleted" => true }]])

    visit "/admin/plugins/discourse-ai/ai-agents/#{agent_id}/edit"

    agent_editor_page.open_tools.configure_tool("Read")
    expect(page).not_to have_selector("input[name='toolOptions.Read.got_deleted']")
    agent_editor_page.tool_options_form.field("toolOptions.Read.read_private").check
    agent_editor_page.apply_tools
    form.submit
    expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))

    visit "/admin/plugins/discourse-ai/ai-agents/#{agent_id}/edit"
    agent_editor_page.open_tools.configure_tool("Read")
    expect(agent_editor_page.tool_options_form.field("toolOptions.Read.read_private")).to be_checked
  end

  it "saves and reloads selected subagents" do
    child = Fabricate(:ai_agent, name: "Individual fact checker", enabled: true)
    parent = Fabricate(:ai_agent, name: "Lead fact checker")

    agent_editor_page.visit_edit(parent)
    expect(agent_editor_page).to have_no_subagent_option(parent)
    agent_editor_page.select_subagent(child)

    expect(agent_editor_page).to have_selected_subagent(child)
    expect(agent_editor_page).to have_subagent_summary(1)
    expect(agent_editor_page).to have_floating_actions

    agent_editor_page.form.submit
    expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))
    expect(parent.reload.subagent_ids).to eq([child.id])

    agent_editor_page.visit_edit(parent)

    expect(agent_editor_page).to have_selected_subagent(child)
    expect(agent_editor_page).to have_subagent_summary(1)

    child.update!(enabled: false)
    agent_editor_page.visit_edit(parent)

    expect(agent_editor_page).to have_disabled_subagent(child)

    agent_editor_page.clear_subagents.form.submit
    expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))
    expect(parent.reload.subagent_ids).to eq([])
  end

  # parity: plugin-ai.agents.system-readonly
  it "prevents deletion or editing of system agents" do
    visit "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}/edit"
    expect(page).not_to have_selector(".ai-agent-editor__delete")
    expect(form.field("system_prompt")).to be_disabled
    expect(agent_editor_page).to have_subagent_selector_disabled
  end

  it "starts an unsaved custom agent by duplicating a system agent" do
    source_agent =
      AiAgent.find(DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::PostRawTranslator])

    agent_editor_page.visit_edit(source_agent).duplicate

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents/new?copyFrom=-28")
    expect(agent_editor_page).to have_form_field_value("name", "Copy of #{source_agent.name}")
    expect(agent_editor_page).to have_form_field_value("description", source_agent.description)
    expect(agent_editor_page).to have_form_field_value("system_prompt", source_agent.system_prompt)
    expect(agent_editor_page).to have_agent_enabled_state(false)
    expect(form.field("system_prompt")).not_to be_disabled

    find(".back-button").click

    expect(page).not_to have_selector(".ai-agent-list__name", text: "Copy of #{source_agent.name}")

    find(".ai-agent-list-editor__new-button").click

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents/new")
    expect(agent_editor_page).to have_form_field_value("name", "")
  end

  # parity: plugin-ai.agents.list.search
  # parity: plugin-ai.agents.duplicate
  it "starts a duplicate from the searchable agent list" do
    source_agent = Fabricate(:ai_agent, name: "猫 Translator", enabled: true)
    other_agent = Fabricate(:ai_agent, name: "Unrelated custom agent")

    agent_editor_page.visit_list.open_duplicate_menu.filter_duplicates("猫")

    expect(agent_editor_page).to have_duplicate_option(source_agent.name)
    expect(agent_editor_page).to have_no_duplicate_option(other_agent.name)

    agent_editor_page.duplicate_from_list(source_agent.name)

    expect(page).to have_current_path(
      "/admin/plugins/discourse-ai/ai-agents/new?copyFrom=#{source_agent.id}",
    )
    expect(agent_editor_page).to have_form_field_value("name", "Copy of #{source_agent.name}")
    expect(agent_editor_page).to have_agent_enabled_state(false)
  end

  it "opens a saved duplicate containing RAG uploads on its edit route" do
    embedding_definition = Fabricate(:embedding_definition)
    SiteSetting.ai_embeddings_selected_model = embedding_definition.id
    SiteSetting.ai_embeddings_enabled = true
    source_agent = Fabricate(:ai_agent, description: "a" * 2000)
    upload = Fabricate(:upload, user: admin)
    UploadReference.ensure_exist!(upload_ids: [upload.id], target: source_agent)

    agent_editor_page.visit_edit(source_agent).duplicate

    expect(page).to have_content(upload.original_filename)

    form.submit

    expect(page).to have_current_path(%r{/admin/plugins/discourse-ai/ai-agents/\d+/edit})
    expect(page).to have_content(upload.original_filename)
  end

  it "creates a distinct user when a saved duplicate needs one" do
    llm_model = Fabricate(:llm_model)
    source_agent =
      Fabricate(
        :ai_agent,
        name: "Mention helper",
        allow_topic_mentions: true,
        default_llm_id: llm_model.id,
      )
    source_user = source_agent.create_user!

    agent_editor_page.visit_edit(source_agent).duplicate

    expect(agent_editor_page).to have_no_agent_user
    form.field("enabled").toggle

    form.submit

    expect(page).to have_current_path(%r{/admin/plugins/discourse-ai/ai-agents/\d+/edit})
    expect(agent_editor_page).to have_agent_user
    expect(agent_editor_page).to have_no_agent_user(source_user.username)
  end

  it "floats the actions when admins edit a newly enabled agent" do
    agent = Fabricate(:ai_agent, enabled: false)
    agent_editor_page.visit_edit(agent)
    expect(agent_editor_page).to have_agent_enabled_state(false)
    expect(agent_editor_page).to have_no_floating_actions

    form.field("enabled").toggle
    expect(agent_editor_page).to have_agent_enabled_state(true)
    expect(agent_editor_page).to have_no_floating_actions

    form.field("name").fill_in("Updated agent")
    expect(agent_editor_page).to have_floating_actions
  end

  it "lets admins enable an agent without losing or saving its draft name" do
    agent = Fabricate(:ai_agent, enabled: false)
    original_name = agent.name
    updated_name = "Updated agent"
    agent_editor_page.visit_edit(agent)
    expect(agent_editor_page).to have_agent_enabled_state(false)

    form.field("name").fill_in(updated_name)
    form.field("enabled").toggle

    expect(agent_editor_page).to have_agent_enabled_state(true)
    expect(agent.reload.enabled).to eq(true)
    expect(agent.name).to eq(original_name)
    expect(agent_editor_page).to have_form_field_value("name", updated_name)
  end

  it "keeps the actions floating when saving fails" do
    agent = Fabricate(:ai_agent)
    existing_agent = Fabricate(:ai_agent, name: "Existing agent")

    agent_editor_page.visit_edit(agent)
    form.field("name").fill_in(existing_agent.name)
    form.submit

    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t("js.generic_error_with_reason", error: "Name has already been taken"),
    )
    expect(agent_editor_page).to have_floating_actions
  end

  # parity: plugin-ai.agents.edit
  it "lets admins change priority without losing a draft name" do
    agent = Fabricate(:ai_agent, priority: false)
    updated_name = "Update agent 1"

    agent_editor_page.visit_edit(agent)
    form.field("name").fill_in(updated_name)
    form.field("priority").toggle

    expect(agent.reload.priority).to eq(true)
    expect(agent_editor_page).to have_form_field_value("name", updated_name)
  end

  # parity: plugin-ai.nav.breadcrumbs
  it "can navigate the AI plugin with breadcrumbs" do
    visit "/admin/plugins/discourse-ai/ai-agents"
    expect(page).to have_css(".d-breadcrumbs")
    expect(page).to have_css(".d-breadcrumbs__item", count: 4)
    find(".d-breadcrumbs__item", text: I18n.t("admin_js.admin.plugins.title")).click
    expect(page).to have_current_path("/admin/plugins")
  end

  # parity: plugin-ai.agents.legacy-redirect
  it "redirects legacy ai-personas routes to ai-agents" do
    agent = Fabricate(:ai_agent)

    visit "/admin/plugins/discourse-ai/ai-personas"
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents")

    visit "/admin/plugins/discourse-ai/ai-personas/new"
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents/new")

    visit "/admin/plugins/discourse-ai/ai-personas/#{agent.id}/edit"
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents/#{agent.id}/edit")
  end

  it "allows selecting a subset of MCP tools for an agent" do
    agent = Fabricate(:ai_agent, name: "Test Agent")
    mcp_server = Fabricate(:ai_mcp_server, name: "GitHub", last_health_status: "healthy")

    DiscourseAi::Mcp::ToolRegistry.stubs(:tool_definitions_for).returns([])
    DiscourseAi::Mcp::ToolRegistry
      .stubs(:tool_definitions_for)
      .with(mcp_server)
      .returns(
        [
          {
            "name" => "search_issues",
            "title" => "Search issues",
            "description" => "Search GitHub issues",
            "inputSchema" => {
              "type" => "object",
              "properties" => {
                "query" => {
                  "type" => "string",
                  "description" => "Search query",
                },
              },
              "required" => ["query"],
            },
          },
          {
            "name" => "create_issue",
            "title" => "Create issue",
            "description" => "Create a GitHub issue",
            "inputSchema" => {
              "type" => "object",
              "properties" => {
                "title" => {
                  "type" => "string",
                  "description" => "Issue title",
                },
              },
              "required" => ["title"],
            },
          },
        ],
      )

    agent_editor_page.visit_edit(agent)
    agent_editor_page.open_tools
    agent_editor_page.open_mcp_group(mcp_server)
    agent_editor_page.set_mcp_tool(mcp_server, "search_issues", checked: true).apply_tools

    expect(agent_editor_page).to have_selected_tool("Search issues")
    expect(page).to have_css(
      ".ai-agent-tool-summary__mcp-count",
      text: I18n.t("js.discourse_ai.ai_agent.tool_summary.includes_mcp", count: 1),
    )
    agent_editor_page.form.submit

    expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))
    agent_editor_page.visit_edit(agent)
    agent_editor_page.open_tools
    agent_editor_page.open_mcp_group(mcp_server)

    expect(agent_editor_page).to have_mcp_tool(mcp_server, "search_issues", checked: true)
    expect(agent_editor_page).to have_mcp_tool(mcp_server, "create_issue", checked: false)

    agent_editor_page.set_mcp_tool(mcp_server, "search_issues", checked: false).apply_tools
    agent_editor_page.form.submit

    expect(page).to have_content(I18n.t("js.discourse_ai.ai_agent.saved"))
    agent_editor_page.visit_edit(agent)
    agent_editor_page.open_tools
    agent_editor_page.open_mcp_group(mcp_server)

    expect(agent_editor_page).to have_mcp_tool(mcp_server, "search_issues", checked: false)
  end

  it "renders the new agent form when MCP servers exist" do
    Fabricate(:ai_mcp_server, name: "GitHub", enabled: true)
    DiscourseAi::Mcp::ToolRegistry.stubs(:tool_definitions_for).returns(
      [
        {
          "name" => "search_issues",
          "description" => "Search",
          "inputSchema" => {
            "type" => "object",
          },
        },
      ],
    )

    visit "/admin/plugins/discourse-ai/ai-agents/new"

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents/new")
    expect(page).to have_field("name")
  end
end
