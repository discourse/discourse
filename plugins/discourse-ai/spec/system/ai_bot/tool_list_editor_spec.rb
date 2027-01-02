# frozen_string_literal: true

describe "AI Tool List Editor Dropdown" do
  fab!(:admin)

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_enabled = true
    sign_in(admin)
  end

  it "opens the image generation presets from a link, with the button in the page header" do
    Fabricate(:ai_tool)

    visit "/admin/plugins/discourse-ai/ai-tools?presetCategory=image_generation"

    expect(page).to have_css(".d-page-header .ai-tool-list-editor__new-button.-expanded")
    expect(page).to have_css(".ai-tool-preset-item[data-option='image_generation_openai']")
  end

  it "organizes image generation presets by provider and lets the admin return to the main menu" do
    visit "/admin/plugins/discourse-ai/ai-tools"
    expect(page).to have_content("Tools")

    find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button").click
    tool_menu =
      PageObjects::Components::DMenu.new(
        find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button"),
      )

    expect(tool_menu).to have_css(".btn[data-option='browse_web_jina']")
    expect(tool_menu).to have_css(".btn[data-option='exchange_rate']")
    expect(tool_menu).to have_css(".btn[data-option='stock_quote']")
    expect(tool_menu).to have_css(".btn[data-option='image_generation_category']")
    expect(tool_menu).to have_css(".btn[data-option='empty_tool']")

    expect(page).not_to have_css(".ai-tool-preset-item[data-option='image_generation_openai']")

    tool_menu.option(".btn[data-option='image_generation_category']").click

    expect(page).to have_css(
      ".ai-tool-preset-item[data-option='image_generation_openai']",
      text: "GPT Image 2.6 Flare",
    )
    expect(page).to have_css(
      ".ai-tool-preset-item[data-option='image_generation_openai_sunburst']",
      text: "GPT Image 2.6 Sunburst",
    )
    expect(page).to have_css(
      ".ai-tool-preset-item[data-option='image_generation_gemini']",
      text: "Nano Banana 2.1",
    )
    expect(page).to have_css(
      ".ai-tool-preset-item[data-option='image_generation_gemini_pro']",
      text: "Nano Banana Pro",
    )
    expect(page).to have_css(
      ".ai-tool-preset-item[data-option='image_generation_flux2']",
      text: "FLUX 2 Pro",
    )
    expect(page).to have_css(".btn[data-option='image_generation_custom']")

    expect(page).not_to have_css(".btn[data-option='browse_web_jina']")

    presets = page.all(".ai-tool-preset-item")
    provider_order = presets.map { |preset| preset.find(".ai-tool-preset-provider").text }
    expect(provider_order).to eq(provider_order.sort)
    expect(page).to have_css(".dropdown-menu__divider", count: 2)
    expect(page).to have_css(".btn[data-option='image_generation_custom']", count: 1)

    find(".btn-transparent .d-icon-chevron-left").ancestor(".btn-transparent").click
    expect(tool_menu).to have_css(".btn[data-option='browse_web_jina']")
    expect(tool_menu).to have_css(".btn[data-option='exchange_rate']")
    expect(tool_menu).to have_css(".btn[data-option='image_generation_category']")
    expect(page).to have_no_css(".ai-tool-preset-item[data-option='image_generation_openai']")
  end

  it "opens the blank tool template for a retired preset link" do
    visit "/admin/plugins/discourse-ai/ai-tools/new?presetId=retired_tool"

    empty_tool = AiTool.presets.find { |preset| preset[:preset_id] == "empty_tool" }
    expect(PageObjects::Components::CodeEditor.new).to have_value(empty_tool[:script])
  end

  it "resets the menu on close and opens the selected image generation preset" do
    visit "/admin/plugins/discourse-ai/ai-tools"

    find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button").click
    tool_menu =
      PageObjects::Components::DMenu.new(
        find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button"),
      )

    tool_menu.option(".btn[data-option='image_generation_category']").click

    expect(page).to have_css(".ai-tool-preset-item[data-option='image_generation_openai']")
    page.find("body").click
    find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button").click
    expect(tool_menu).to have_css(".btn[data-option='browse_web_jina']")
    expect(page).to have_no_css(".ai-tool-preset-item[data-option='image_generation_openai']")

    tool_menu.option(".btn[data-option='image_generation_category']").click
    find(".ai-tool-preset-item[data-option='image_generation_openai']").click

    expect(page).to have_current_path(
      %r{/admin/plugins/discourse-ai/ai-tools/new\?presetId=image_generation_openai},
    )

    expect(page).to have_field("tool_name", with: "image_generation_openai")
    expect(page).to have_field("name", with: "GPT Image 2.6 Flare")
  end

  it "navigates to new tool page when clicking non-category preset" do
    visit "/admin/plugins/discourse-ai/ai-tools"

    find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button").click
    tool_menu =
      PageObjects::Components::DMenu.new(
        find(".ai-tool-list-editor__new-button, .ai-tool-list-editor__empty-new-button"),
      )

    tool_menu.option(".btn[data-option='exchange_rate']").click

    expect(page).to have_current_path(
      %r{/admin/plugins/discourse-ai/ai-tools/new\?presetId=exchange_rate},
    )

    expect(page).to have_content(
      I18n.t("js.discourse_ai.tools.generated_tool_name", name: "exchange_rate"),
    )
    expect(page).to have_field("name", with: "Exchange Rate")
  end

  it "shows preset wizard dropdown from empty state button" do
    visit "/admin/plugins/discourse-ai/ai-tools"

    find(".ai-tool-list-editor__empty-new-button").click
    tool_menu = PageObjects::Components::DMenu.new(find(".ai-tool-list-editor__empty-new-button"))

    expect(tool_menu).to have_css(".btn[data-option='browse_web_jina']")
    expect(tool_menu).to have_css(".btn[data-option='exchange_rate']")
    expect(tool_menu).to have_css(".btn[data-option='stock_quote']")
    expect(tool_menu).to have_css(".btn[data-option='image_generation_category']")
    expect(tool_menu).to have_css(".btn[data-option='empty_tool']")
  end

  it "displays credential name after creating a new secret and saving an MCP server" do
    DiscourseAi::Mcp::ToolRegistry.stubs(:tool_definitions_for).returns([])

    visit "/admin/plugins/discourse-ai/ai-tools/mcp-servers/new"

    form = PageObjects::Components::FormKit.new("form.ai-mcp-server-editor")

    form.field("name").fill_in("Test MCP")
    form.field("description").fill_in("A test server")
    form.field("url").fill_in("https://mcp.example.com")
    form.field("auth_type").select("header_secret")

    find(".ai-secret-selector__add-btn").click

    modal = PageObjects::Components::FormKit.new(".ai-secret-create-modal form")
    modal.field("name").fill_in("My API Key")
    modal.field("secret").fill_in("sk-secret-123")
    modal.submit

    expect(page).to have_no_css(".ai-secret-create-modal")

    secret_selector = PageObjects::Components::AiSelect.new(".ai-secret-selector__dropdown")
    expect(secret_selector).to have_selected_name("My API Key")

    form.submit

    expect(page).to have_current_path(%r{/admin/plugins/discourse-ai/ai-tools/mcp-servers/\d+})

    secret_selector = PageObjects::Components::AiSelect.new(".ai-secret-selector__dropdown")
    expect(secret_selector).to have_selected_name("My API Key")
  end
end
