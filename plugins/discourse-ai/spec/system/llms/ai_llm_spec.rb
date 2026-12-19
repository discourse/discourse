# frozen_string_literal: true

RSpec.describe "Managing LLM configurations" do
  fab!(:admin)
  fab!(:ai_secret) { Fabricate(:ai_secret, name: "Test API Key", secret: "abcd") }

  let(:page_header) { PageObjects::Components::DPageHeader.new }
  let(:form) { PageObjects::Components::FormKit.new("form") }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    sign_in(admin)
  end

  # parity: plugin-ai.llms.new.preset
  it "correctly sets defaults" do
    visit "/admin/plugins/discourse-ai/ai-models/new?type=llm"

    within("[data-template-id='anthropic-claude-opus-5-5']") do
      expect(page).to have_content(
        I18n.t("js.discourse_ai.llms.model_description.anthropic-claude-opus-5-5"),
      )
      find("button").click
    end

    secret_selector = PageObjects::Components::SelectKit.new(".ai-secret-selector__dropdown")
    secret_selector.expand
    secret_selector.select_row_by_value(ai_secret.id)

    form.submit

    expect(page).to have_current_path(%r{/admin/plugins/discourse-ai/ai-llms/\d+/edit})

    llm = LlmModel.order(:id).last

    expect(llm.ai_secret_id).to eq(ai_secret.id)
    expect(llm.api_key).to eq("abcd")

    preset = DiscourseAi::Completions::Llm.presets.find { |p| p[:id] == "anthropic" }
    model_preset = preset[:models].find { |m| m[:name] == "claude-opus-5-5" }

    expect(llm.name).to eq("claude-opus-5-5")
    expect(llm.url).to eq(preset[:endpoint])
    expect(llm.tokenizer).to eq(preset[:tokenizer].to_s)
    expect(llm.max_prompt_tokens.to_i).to eq(model_preset[:tokens])
    expect(llm.provider).to eq("anthropic")
    expect(llm.display_name).to eq(model_preset[:display_name])
    expect(llm.provider_params).to include(
      "prompt_caching" => "tool_results",
      "enable_reasoning" => true,
      "adaptive_thinking" => true,
    )
  end

  it "falls back to manual configuration for a retired model template" do
    visit "/admin/plugins/discourse-ai/ai-llms/new?llmTemplate=open_router-retired-model"

    expect(form.field("name")).to have_value("")
    expect(form.field("display_name")).to have_value("")
  end

  # parity: plugin-ai.llms.new.manual
  it "manually configures an LLM" do
    llm_count = LlmModel.count

    visit "/admin/plugins/discourse-ai/ai-models"

    expect(page_header).to be_visible

    find(".ai-models-list__new-button").click()
    expect(page_header).to be_hidden

    find("[data-model-type='llm'] button").click()
    find("[data-template-id='none'] button").click()

    expect(page_header).to be_hidden

    form.field("display_name").fill_in("Self-hosted LLM")
    form.field("name").fill_in("llava-hf/llava-v1.6-mistral-7b-hf")
    form.field("url").fill_in("srv://self-hostest.test")

    secret_selector = PageObjects::Components::SelectKit.new(".ai-secret-selector__dropdown")
    secret_selector.expand
    secret_selector.select_row_by_value(ai_secret.id)

    form.field("max_prompt_tokens").fill_in(8000)
    form.field("provider").select("vllm")
    form.field("tokenizer").select("DiscourseAi::Tokenizer::Llama3Tokenizer")
    form.field("max_output_tokens").fill_in(2000)
    form.field("vision_mode").select("native")
    form.submit

    expect(page).to have_current_path(%r{/admin/plugins/discourse-ai/ai-llms/\d+/edit})
    llm = LlmModel.order(:id).last
    expect(llm.max_output_tokens.to_i).to eq(2000)

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-llms/#{llm.id}/edit")

    form.field("max_output_tokens").fill_in(2001)
    form.submit
    expect(PageObjects::Components::Toasts.new).to have_success(
      I18n.t("js.discourse_ai.llms.saved"),
    )

    find(".back-button").click
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-models")

    expect(page).to have_selector(".ai-models-list .ai-llm-list__row", text: "Self-hosted LLM")

    llm.reload
    expect(llm.display_name).to eq("Self-hosted LLM")
    expect(llm.name).to eq("llava-hf/llava-v1.6-mistral-7b-hf")
    expect(llm.url).to eq("srv://self-hostest.test")
    expect(llm.tokenizer).to eq("DiscourseAi::Tokenizer::Llama3Tokenizer")
    expect(llm.max_prompt_tokens.to_i).to eq(8000)
    expect(llm.provider).to eq("vllm")
    expect(llm.max_output_tokens.to_i).to eq(2001)
    expect(llm.vision_enabled).to eq(true)
    expect(llm.ai_secret_id).to eq(ai_secret.id)

    expect(LlmModel.count).to eq(llm_count + 1)
  end

  it "links usage labels to their configuration pages" do
    SiteSetting.discourse_automation_enabled = true
    llm_model = Fabricate(:llm_model)
    SiteSetting.ai_bot_enabled_llms = llm_model.id.to_s
    automation = Fabricate(:automation, script: "llm_report", name: "LLM report", enabled: true)
    automation.fields.create!(
      component: "text",
      name: "model",
      metadata: {
        value: llm_model.id,
      },
      target: "script",
    )

    visit "/admin/plugins/discourse-ai/ai-models"

    within("[data-llm-id='#{llm_model.name}'] .ai-llm-list-editor__usages") do
      expect(page).to have_link(
        I18n.t("js.discourse_ai.llms.usage.ai_bot"),
        href:
          "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::BOT_ID}/edit",
      )
      expect(page).to have_link(
        I18n.t("js.discourse_ai.llms.usage.automation", agent: automation.name),
        href: "/admin/plugins/automation/automation/#{automation.id}",
      )
    end
  end

  context "when changing the provider" do
    # parity: plugin-ai.llms.edit
    it "has the correct provider params when visiting the edit page" do
      llm =
        Fabricate(:llm_model, provider: "anthropic", provider_params: { enable_reasoning: true })
      visit "/admin/plugins/discourse-ai/ai-llms/#{llm.id}/edit"

      expect(form).to have_field_with_name("provider_params.disable_native_tools")
      expect(form).to have_field_with_name("provider_params.reasoning_tokens")

      reasoning = form.field("provider_params.enable_reasoning")
      expect(reasoning).to be_checked
    end

    it "offers provider-specific parameters and allows a URL only for vLLM" do
      visit "/admin/plugins/discourse-ai/ai-models/new?type=llm"
      find("[data-template-id='none'] button").click()
      form.field("provider").select("vllm")

      expect(form).to have_field_with_name("url")
      expect(form).to have_field_with_name("provider_params.disable_system_prompt")
      expect(form).to have_field_with_name("provider_params.disable_native_tools")

      form.field("provider").select("aws_bedrock")

      # missing option from bedrock, maybe we should add
      expect(form).to have_no_field_with_name("provider_params.disable_streaming")
      expect(form).to have_field_with_name("provider_params.disable_native_tools")
      expect(form).to have_field_with_name("provider_params.effort")
      expect(form).to have_no_field_with_name("url")
    end
  end

  context "with quotas" do
    fab!(:llm_model_1) { Fabricate(:llm_model, name: "claude-2") }
    fab!(:group_1, :group)

    fab!(:quota) { Fabricate(:llm_quota, group: group_1, llm_model: llm_model_1, max_tokens: 1000) }

    # parity: plugin-ai.llms.quotas
    it "shows the existing quota, adds another one and removes quotas down to none" do
      visit "/admin/plugins/discourse-ai/ai-llms/#{llm_model_1.id}/edit"
      expect(page).to have_selector(".ai-llm-quotas__item", text: group_1.name)

      find(".ai-llm-editor__add-quota-btn").click
      select_kit = PageObjects::Components::SelectKit.new(".group-chooser")
      select_kit.expand
      select_kit.select_row_by_value(1)
      form = PageObjects::Components::FormKit.new(".ai-llm-quota-modal form")
      form.field("max_tokens").fill_in(2000)
      form.submit

      new_group_name = Group.find(1).name
      expect(page).to have_selector(".ai-llm-quotas__item", text: new_group_name)
      expect(page).to have_selector(".ai-llm-quotas__item", text: group_1.name)

      find(".ai-llm-quotas__item", text: group_1.name).find(".ai-llm-quotas__delete-btn").click
      expect(page).to have_no_selector(".ai-llm-quotas__item", text: group_1.name)
      expect(page).to have_selector(".ai-llm-quotas__item", text: new_group_name)

      find(".ai-llm-quotas__delete-btn").click
      expect(page).to have_no_selector(".ai-llm-quotas__item")
    end
  end

  context "when seeded LLM is present" do
    fab!(:llm_model, :seeded_model)

    it "shows the CDCK provider label and description for a seeded LLM" do
      visit "/admin/plugins/discourse-ai/ai-models"
      expect(page).to have_css(
        "[data-llm-id='cdck-hosted']",
        text: I18n.t("js.discourse_ai.llms.providers.CDCK"),
      )

      desc = I18n.t("js.discourse_ai.llms.preseeded_model_description", model: llm_model.name)

      expect(page).to have_css(
        "[data-llm-id='#{llm_model.name}'] .ai-models-list__description",
        text: desc,
      )
    end
  end
end
