# frozen_string_literal: true

RSpec.describe "Admin AI features configuration" do
  fab!(:admin)
  fab!(:default_llm, :fake_model)
  fab!(:group_1, :group)
  fab!(:group_2, :group)
  fab!(:summarization_agent) { Fabricate(:ai_agent, allowed_group_ids: [group_1.id, group_2.id]) }
  let(:header_switch) do
    PageObjects::Components::DToggleSwitch.new(".d-page-header .d-toggle-switch__checkbox")
  end
  let(:page_header) { PageObjects::Components::DPageHeader.new }
  let(:form) { PageObjects::Components::FormKit.new("form") }
  let(:ai_features_page) { PageObjects::Pages::AdminAiFeatures.new }

  before do
    enable_current_plugin
    SiteSetting.ai_default_llm_model = default_llm.id
    SiteSetting.ai_summarization_enabled = true
    SiteSetting.ai_summarization_agent = summarization_agent.id
    sign_in(admin)
  end

  it "opens a feature's editor from the AI page, in the feature's tabs" do
    visit "/admin/features/ai"
    find(".admin-feature-card[data-feature-id='summaries'] .admin-feature-card__link").click

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-features/summarization/edit")
    expect(page).to have_css(
      ".admin-feature-item[data-feature-id='summaries'] .admin-settings-form",
    )
    expect(page).to have_css(".sidebar-section-link[data-link-name='admin_ia_section_ai'].active")

    visit "/admin/features/search/ai-search"

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-features/search/edit")
    expect(page).to have_css(".admin-feature-item[data-feature-id='search'] .admin-settings-form")
    expect(page).to have_css(
      ".sidebar-section-link[data-link-name='admin_ia_section_members'].active",
    )
    expect(page).to have_css(
      ".admin-feature-item__tab.active[data-tab-id='ai-search'] a[href$='/ai-features/search/edit']",
    )
  end

  it "hops straight from one module editor to another" do
    visit "/admin/plugins/discourse-ai/ai-features/summarization/edit"
    expect(page).to have_css("[data-module-name='summarization'] .admin-settings-form")
    crumbs = all(".d-breadcrumbs__item").map(&:text)

    %w[embeddings automation_triage summarization].each do |module_name|
      page.execute_script(<<~JS, module_name)
        window.Discourse.__container__
          .lookup("service:router")
          .transitionTo("adminPlugins.show.discourse-ai-features.edit", arguments[0]);
      JS
      expect(page).to have_css(".admin-ai-features-edit[data-module-name='#{module_name}']")
    end

    expect(page).to have_css("[data-module-name='summarization'] .admin-settings-form")
    expect(all(".d-breadcrumbs__item").map(&:text)).to eq(crumbs)
  end

  it "lets admins filter modules, see who can use topic summaries, and open summarization settings" do
    all_modules = DiscourseAi::Configuration::Module.all.select(&:visible?)
    configured_count = all_modules.count(&:enabled?)
    ai_features_page.visit
    ai_features_page.toggle_enabled

    expect(ai_features_page).to have_listed_modules(configured_count)

    ai_features_page.expand_module("summarization")
    expect(ai_features_page).to have_feature_agent("topic_summaries", summarization_agent.name)
    expect(ai_features_page).to have_feature_groups("topic_summaries", [group_1.name, group_2.name])
    ai_features_page.expand_module("summarization")

    ai_features_page.toggle_not_enabled

    expect(ai_features_page).to have_listed_modules(all_modules.size - configured_count)

    screenshot_marker(label: "ai-admin-features")

    ai_features_page.show_all_modules
    ai_features_page.click_edit_module("summarization")
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-features/summarization/edit")
    expect(page).to have_css(".admin-settings-form .admin-settings-form__card")
    expect(page).to have_css(".form-kit__field")
  end

  it "opens the Bot section from external bot setup and toggles an external agent without scrolling" do
    SiteSetting.ai_bot_enabled = false
    agent = Fabricate(:ai_agent, external_bot: true, user: Fabricate(:bot, interactive_bot: true))

    visit "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external"
    click_link "Review in Features"

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-features?expand=bot")
    expect(page).to have_css(
      "[data-module-name='bot'] .ai-features-module-row__expand[aria-expanded='true']",
    )

    page.refresh
    toggle = ai_features_page.chatbot_toggle(agent)
    expect(toggle).to be_checked
    page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", toggle.label_component)
    scroll_position = page.evaluate_script("window.scrollY")

    toggle.toggle
    expect(toggle).to be_unchecked
    expect(agent.reload).not_to be_enabled
    expect(page.evaluate_script("window.scrollY")).to be_within(1).of(scroll_position)

    toggle.toggle
    expect(toggle).to be_checked
    expect(agent.reload).to be_enabled
    expect(page.evaluate_script("window.scrollY")).to be_within(1).of(scroll_position)
    expect(SiteSetting.ai_bot_enabled).to eq(false)

    find("[data-module-name='bot'] .ai-features-module-row__expand").click
    expect(page).to have_no_css(".ai-features-chatbot-agents")
  end

  it "lists Discover and Ask AI as separate search features" do
    ask_ai_agent = Fabricate(:ai_agent)
    query_rewriter = Fabricate(:ai_agent)
    follow_up_agent =
      Fabricate(
        :ai_agent,
        allow_personal_messages: true,
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
      )
    enable_legacy_discover
    SiteSetting.ai_discover_agent = summarization_agent.id
    SiteSetting.ai_ask_ai_enabled = true
    SiteSetting.ai_ask_ai_agent = ask_ai_agent.id
    SiteSetting.ai_ask_ai_query_rewriter_agent = query_rewriter.id
    SiteSetting.ai_ask_ai_follow_up_agent = follow_up_agent.id

    ai_features_page.visit
    ai_features_page.toggle_enabled
    ai_features_page.expand_module("search")

    expect(ai_features_page).to have_feature("discoveries", "Discover (deprecated)")
    expect(ai_features_page).to have_feature("ask_ai", "Ask AI")
    expect(ai_features_page).to have_feature_agent("discoveries", summarization_agent.name)
    expect(ai_features_page).to have_feature_agent("ask_ai", ask_ai_agent.name)
    expect(ai_features_page).to have_feature_agent("ask_ai", query_rewriter.name)
    expect(ai_features_page).to have_feature_agent("ask_ai", follow_up_agent.name)
  end

  it "shows Search as enabled with Ask AI on and Discover hidden" do
    SiteSetting.ai_ask_ai_enabled = true

    ai_features_page.visit
    expect(ai_features_page).to have_module_status("search", enabled: true)

    ai_features_page.toggle_enabled
    ai_features_page.expand_module("search")
    expect(ai_features_page).to have_feature("ask_ai", "Ask AI")
    expect(ai_features_page).to have_no_feature("discoveries")
  end

  it "only allows existing enabled sites to configure Discover" do
    enable_legacy_discover

    page.visit(
      "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::SEARCH_ID}/edit",
    )

    expect(form.field("ai_discover_enabled")).to be_enabled

    SiteSetting.ai_discover_enabled = false

    page.visit(
      "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::SEARCH_ID}/edit",
    )

    expect(form).to have_no_enabled_field_with_name("ai_discover_enabled")
  end

  it "lets admins enable and disable modules and features from the list" do
    ai_features_page.visit
    ai_features_page.expand_module("summarization")

    expect(ai_features_page).to have_module_enabled("summarization")
    expect(ai_features_page).to have_no_feature_toggle("topic_summaries")
    expect(ai_features_page).to have_feature_disabled("gists")

    ai_features_page.toggle_feature("gists")

    expect(ai_features_page).to have_feature_enabled("gists")
    try_until_success { expect(SiteSetting.ai_summary_gists_enabled).to eq(true) }

    ai_features_page.toggle_module("summarization")

    expect(ai_features_page).to have_module_disabled("summarization")
    try_until_success { expect(SiteSetting.ai_summarization_enabled).to eq(false) }
    expect(
      PageObjects::Components::DToggleSwitch.new(
        ".ai-features-feature-row[data-feature-name='gists'] .ai-feature-setting-toggle",
      ),
    ).to be_disabled
  end

  it "takes admins to Spam, Translation, and Post Illustrator setup" do
    ai_features_page.visit
    ai_features_page.click_set_up_module("spam")
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-spam")

    ai_features_page.visit
    ai_features_page.click_set_up_module("translation")
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-translations")

    ai_features_page.visit
    ai_features_page.expand_module("ai_helper")

    find(
      ".ai-features-feature-row[data-feature-name='post_illustrator'] a.ai-features-feature-row__setup-note",
    ).click

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-tools")
    expect(page).to have_css(
      ".ai-tool-list-editor__new-button[aria-expanded='true'], .ai-tool-list-editor__empty-new-button[aria-expanded='true']",
    )
    expect(page).to have_content("GPT Image 2.6 Flare")
  end

  it "offers to add an embedding model when none exists" do
    EmbeddingDefinition.delete_all

    page.visit(
      "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::EMBEDDINGS_ID}/edit",
    )
    find(".ai-feature-editor__missing-choices[data-setting='ai_embeddings_selected_model'] a").click

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-models/new?type=embedding")
  end

  it "redirects the generic translation settings page to the translations page" do
    page.visit(
      "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::TRANSLATION_ID}/edit",
    )

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-translations")
  end

  it "renders group_list settings as group selectors" do
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_allowed_groups = "#{group_1.id}|#{group_2.id}"

    page.visit(
      "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::BOT_ID}/edit",
    )

    expect(page).to have_css(".admin-settings-form")

    field = form.field("ai_bot_allowed_groups")
    expect(field.component).to have_css(".list-setting, .d-select")
    expect(field.component).to have_content(group_1.name)
    expect(field.component).to have_content(group_2.name)
  end

  it "displays LLM names in compact_list settings" do
    llm1 = Fabricate(:llm_model, display_name: "Test LLM Alpha")
    llm2 = Fabricate(:llm_model, display_name: "Test LLM Beta")

    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_enabled_llms = "#{llm1.id}|#{llm2.id}"

    page.visit(
      "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::BOT_ID}/edit",
    )

    expect(page).to have_css(".admin-settings-form")

    field = form.field("ai_bot_enabled_llms")
    expect(field.component).to have_content("Test LLM Alpha")
    expect(field.component).to have_content("Test LLM Beta")
  end

  it "configures review queue suggestions from the AI features page" do
    model = Fabricate(:decision_model)
    ai_features_page.visit
    ai_features_page.toggle_not_enabled
    ai_features_page.click_set_up_module("review_queue")
    header_switch.toggle
    form.field("ai_reviewable_action_decision_model").select(model.id.to_s)
    form.field("ai_reviewable_detection_min_confidence").fill_in("0.9")
    form.field("ai_reviewable_action_min_confidence").fill_in("0.75")
    form.submit
    expect(PageObjects::Components::Toasts.new).to have_success(I18n.t("js.saved"))

    click_link I18n.t("js.discourse_ai.features.back")
    ai_features_page.toggle_enabled
    ai_features_page.expand_module("review_queue")
    expect(ai_features_page).to have_feature_decision_model("reviewable_action", model)
    expect(SiteSetting.ai_reviewable_detection_min_confidence).to eq(0.9)
    expect(SiteSetting.ai_reviewable_action_min_confidence).to eq(0.75)
  end

  it "shows the uncertain re-scan description below the checkbox label" do
    model = Fabricate(:decision_model)
    SiteSetting.ai_reviewable_action_decision_model = model.id
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    AiReviewableSuggestion.create!(
      reviewable: Fabricate(:reviewable_queued_post_topic),
      decision_model: model,
      action_name: "approve_post",
      confidence: 0.5,
    )

    ai_features_page.visit
    ai_features_page.click_edit_module("review_queue")
    uncertain = form.field("rescanUncertain")
    expect(uncertain).to be_unchecked
    expect(uncertain.component).to have_css(
      ".form-kit__control-checkbox-description",
      text: I18n.t("js.discourse_ai.review_scan.admin.rescan_description"),
    )
  end

  it "returns to filtered AI suggestions after saving review instructions" do
    SiteSetting.ai_reviewable_action_decision_model = Fabricate(:decision_model).id
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    queue = "/review/bulk?outcome=spam&score_type=reason%3Afast_typer"
    visit(queue)
    find(".ai-scan-summary__instructions").click

    form.field("ai_reviewable_action_custom_instructions").fill_in("Allow links to our docs.")
    form.submit
    expect(PageObjects::Components::Toasts.new).to have_success(I18n.t("js.saved"))

    click_link I18n.t("js.review.back_to_queue")
    expect(page).to have_current_path(queue)
  end

  it "lets admins discover mixed sentiment backends without workflows" do
    decision_model = Fabricate(:decision_model)
    SiteSetting.enable_discourse_workflows = false
    SiteSetting.ai_sentiment_enabled = true
    SiteSetting.ai_sentiment_emotion_enabled = true
    SiteSetting.ai_sentiment_sentiment_classification_strategy = "decision_model"
    SiteSetting.ai_sentiment_sentiment_decision_model = decision_model.id
    SiteSetting.ai_sentiment_emotion_classification_strategy = "agent"
    SiteSetting.ai_sentiment_emotion_agent = summarization_agent.id

    ai_features_page.visit
    ai_features_page.toggle_enabled
    ai_features_page.expand_module("sentiment")

    expect(ai_features_page).to have_feature_decision_model("sentiment", decision_model)
    expect(ai_features_page).to have_feature_agent("emotion", summarization_agent.name)
    expect(ai_features_page).to have_no_feature_groups("sentiment")
    expect(ai_features_page).to have_no_feature_groups("emotion")
  end

  it "surfaces inferred concepts, hides groups, and opens its settings" do
    embedding = Fabricate(:embedding_definition)
    decision_model = Fabricate(:decision_model)
    SiteSetting.ai_embeddings_selected_model = embedding.id
    SiteSetting.ai_embeddings_enabled = true
    SiteSetting.inferred_concepts_enabled = true
    SiteSetting.inferred_concepts_match_decision_model = decision_model.id

    ai_features_page.visit
    ai_features_page.toggle_enabled
    ai_features_page.expand_module("concepts")

    expect(ai_features_page).to have_feature(
      "generate_concepts",
      I18n.t("js.discourse_ai.features.concepts.generate_concepts"),
    )
    expect(ai_features_page).to have_feature(
      "match_concepts",
      I18n.t("js.discourse_ai.features.concepts.match_concepts"),
    )
    expect(ai_features_page).to have_feature(
      "deduplicate_concepts",
      I18n.t("js.discourse_ai.features.concepts.deduplicate_concepts"),
    )
    expect(ai_features_page).to have_feature_decision_model("match_concepts", decision_model)
    expect(ai_features_page).to have_no_feature_groups("generate_concepts")
    expect(ai_features_page).to have_no_feature_groups("match_concepts")
    expect(ai_features_page).to have_no_feature_groups("deduplicate_concepts")

    ai_features_page.click_edit_module("concepts")
    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-features/concepts/edit")
    expect(page).to have_css(".admin-settings-form")
  end

  it "lets admins switch sentiment backends before saving and retain their selections" do
    decision_model = Fabricate(:decision_model)
    SiteSetting.ai_sentiment_sentiment_decision_model = decision_model.id
    SiteSetting.ai_sentiment_emotion_decision_model = decision_model.id
    SiteSetting.ai_sentiment_sentiment_agent = summarization_agent.id

    page.visit(
      "/admin/plugins/discourse-ai/ai-features/#{DiscourseAi::Configuration::Module::SENTIMENT_ID}/edit",
    )

    expect(header_switch).to be_unchecked
    expect(form.field("ai_sentiment_emotion_enabled")).to be_unchecked
    expect(form).to have_no_field_with_name("ai_sentiment_enabled")
    expect(form).to have_no_field_with_name("ai_sentiment_sentiment_classification_strategy")
    header_switch.toggle
    expect(form.field("ai_sentiment_emotion_enabled")).to be_unchecked
    expect(form).to have_no_field_with_name("ai_sentiment_emotion_classification_strategy")
    expect(ai_features_page).to have_dedicated_endpoints_setting
    expect(form).to have_no_field_with_name("ai_sentiment_sentiment_agent")
    expect(form).to have_no_field_with_name("ai_sentiment_sentiment_decision_model")
    expect(form).to have_no_field_with_name("ai_sentiment_model_configs")
    expect(form.field("ai_sentiment_backfill_maximum_posts_per_hour")).to have_value("240")
    expect(form.field("ai_sentiment_backfill_post_max_age_days")).to have_value("60")
    form.field("ai_sentiment_backfill_maximum_posts_per_hour").fill_in("120")
    form.field("ai_sentiment_backfill_post_max_age_days").fill_in("0")

    form.field("ai_sentiment_sentiment_classification_strategy").select("agent")
    expect(form.field("ai_sentiment_sentiment_agent")).to have_value(summarization_agent.id.to_s)
    expect(form).to have_no_field_with_name("ai_sentiment_sentiment_decision_model")

    form.field("ai_sentiment_sentiment_classification_strategy").select("decision_model")
    expect(form).to have_no_field_with_name("ai_sentiment_sentiment_agent")
    expect(form.field("ai_sentiment_sentiment_decision_model")).to have_value(
      decision_model.id.to_s,
    )
    form.submit
    expect(PageObjects::Components::Toasts.new).to have_success(I18n.t("js.saved"))

    page.refresh
    expect(header_switch).to be_checked
    expect(form.field("ai_sentiment_emotion_enabled")).to be_unchecked
    expect(form).to have_no_field_with_name("ai_sentiment_emotion_classification_strategy")
    expect(form.field("ai_sentiment_backfill_maximum_posts_per_hour")).to have_value("120")
    expect(form.field("ai_sentiment_backfill_post_max_age_days")).to have_value("0")
    expect(form.field("ai_sentiment_sentiment_classification_strategy")).to have_value(
      "decision_model",
    )
    expect(form.field("ai_sentiment_sentiment_decision_model")).to have_value(
      decision_model.id.to_s,
    )

    form.field("ai_sentiment_sentiment_classification_strategy").select("agent")
    expect(form.field("ai_sentiment_sentiment_agent")).to have_value(summarization_agent.id.to_s)

    header_switch.toggle
    PageObjects::Components::Dialog.new.click_danger
    form.field("ai_sentiment_emotion_enabled").check
    form.field("ai_sentiment_emotion_classification_strategy").select("decision_model")
    form.submit
    expect(PageObjects::Components::Toasts.new).to have_success(I18n.t("js.saved"))

    page.refresh
    expect(header_switch).to be_unchecked
    expect(form.field("ai_sentiment_emotion_enabled")).to be_checked
    expect(form).to have_no_field_with_name("ai_sentiment_sentiment_classification_strategy")
    expect(form.field("ai_sentiment_emotion_decision_model")).to have_value(decision_model.id.to_s)
  end

  context "with external AI features" do
    let(:fake_plugin) do
      plugin = Plugin::Instance.new
      plugin.path = "#{Rails.root.join("spec/fixtures/plugins/my_plugin/plugin.rb")}"
      plugin
    end

    before do
      DiscourseAi.register_feature(
        module_name: :test_external,
        feature: :test_feature,
        agent_klass: DiscourseAi::TestHelpers::FakeExternalAgent,
        plugin: fake_plugin,
        entry_point: {
          path: "/admin/plugins/discourse-ai/ai-agents/new",
          label: "discourse_ai.features.chatbot.new_agent",
        },
      )
    end

    after do
      DiscoursePluginRegistry._raw_external_ai_features.reject! do |entry|
        entry[:value][:module_name] == :test_external
      end
    end

    it "shows registered external modules and links to where their features can be tried" do
      ai_features_page.visit
      ai_features_page.expand_module("test_external")
      expect(page).to have_content("test_external")
      expect(page).to have_content("test_feature")

      expect(page).to have_link(
        I18n.t("js.discourse_ai.features.chatbot.new_agent"),
        href: "/admin/plugins/discourse-ai/ai-agents/new",
      )
    end
  end
end
