# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::AdminAssistant do
  subject(:assistant) { described_class.new }

  fab!(:admin)
  fab!(:user)

  let(:context) { DiscourseAi::Agents::BotContext.new(user: admin) }
  let(:appearance_tool) { DiscourseAi::Agents::Tools::GenerateAppearanceChange }

  before { enable_current_plugin }

  describe "on-demand tools" do
    it "starts with its upfront and plugin tools, and loads the appearance options on discovery" do
      plugin = Plugin::Instance.new
      plugin_tool = DiscourseAi::Agents::Tools::Time
      removed_tool = DiscourseAi::Agents::Tools::ChangeSiteSetting
      modifier = ->(tools, _agent) { (tools - [removed_tool]) + [plugin_tool] }
      DiscoursePluginRegistry.register_modifier(plugin, :admin_assistant_tools, &modifier)
      context.allow_tool_discovery = true
      prompt = assistant.craft_prompt(context)
      options = "Appearance options for this administrator"

      expect(prompt.tools.map(&:name)).to contain_exactly(
        "tool_discovery",
        "search_meta_discourse",
        "search_discourse_navigation",
        "load_discourse_website_page",
        "search_settings",
        "theme_app_handoff",
        plugin_tool.name,
      )
      expect(context.tool_discovery.lookup([removed_tool.name])[:results].first).not_to include(
        :loaded,
      )
      expect(prompt.system_message_text).to include("load `#{appearance_tool.name}`")
      expect(prompt.messages.first[:content]).not_to include(options)

      context.tool_discovery.lookup([appearance_tool.name])
      assistant.prepare_next_completion(prompt:, context:, llm: nil)

      expect(prompt.tools.map(&:name)).to include(appearance_tool.name)
      expect(prompt.messages.first[:content].scan(options).size).to eq(1)

      removed_tool = appearance_tool
      expect(assistant.craft_prompt(context).system_message_text).not_to include(
        "load `#{appearance_tool.name}`",
      )
    ensure
      DiscoursePluginRegistry.unregister_modifier(plugin, :admin_assistant_tools, &modifier)
    end

    it "knows from the start when to offer connecting the admin's own AI app, in private" do
      context.allow_tool_discovery = true
      expect(assistant.craft_prompt(context).tools.map(&:name)).not_to include("connect_ai_app")

      topic = Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
      context.topic_id = topic.id
      context.private_message = true
      prompt = assistant.craft_prompt(context)

      expect(prompt.tools.map(&:name)).to include("connect_ai_app")
      expect(prompt.system_message_text).to include(
        DiscourseAi::Agents::Tools::ConnectAiApp.custom_system_message.strip,
      )
    end

    it "offers MCP activity only in a conversation nobody else reads" do
      context.allow_tool_discovery = true
      expect(assistant.craft_prompt(context).tools.map(&:name)).not_to include("list_mcp_activity")

      topic = Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
      context.topic_id = topic.id
      context.private_message = true

      expect(assistant.craft_prompt(context).tools.map(&:name)).to include("list_mcp_activity")
    end
  end

  describe "appearance options" do
    fab!(:horizon) do
      SystemThemesManager.sync_theme!("horizon")
      Theme.horizon_theme
    end

    let(:plugin) { Plugin::Instance.new }
    let(:restricted) { %i[palette_authoring theme_authoring style_authoring mcp_theme_access] }
    let(:modifier) do
      proc do |decision, request|
        if restricted.include?(request.feature)
          decision.deny!("#{request.feature} needs an upgrade.")
        end
        decision
      end
    end

    before { plugin.register_modifier(:admin_assistant_feature_access, &modifier) }

    after do
      DiscoursePluginRegistry.unregister_modifier(
        plugin,
        :admin_assistant_feature_access,
        &modifier
      )
    end

    def appearance_options(prompt)
      prompt.messages.first[:content][/Appearance options for this administrator.*/m]
    end

    it "offers only what the site allows, with the reasons for the rest" do
      options = appearance_options(assistant.craft_prompt(context))

      expect(options).to include(
        "Colors: only the palettes the site already has",
        "palette_authoring needs an upgrade.",
        "Fonts: available",
        "font sizes, spacing or hiding elements: not available: style_authoring needs an upgrade.",
        "Themes this site has, which install_popular_theme can switch to with theme_id:",
        "  - #{Theme.horizon_theme.name} (theme_id #{Theme.horizon_theme.id}).",
        "Ready-made themes: installing them isn't available: theme_authoring needs an upgrade.",
        "own AI app: not available: mcp_theme_access needs an upgrade.",
      )
    end

    it "follows a plan change in the next reply" do
      expect(appearance_options(assistant.craft_prompt(context))).to include(
        "only the palettes the site already has",
      )

      restricted.clear
      options = appearance_options(assistant.craft_prompt(context))

      expect(options).to include(
        "new light and dark palettes",
        "font sizes, spacing or hiding elements: available.",
        "Ready-made themes install_popular_theme can install with theme:",
      )
      expect(options).not_to include("needs an upgrade")
      expect(options.scan("Appearance options for this administrator").size).to eq(1)
    end

    it "offers themes first, with the ones the site has and the ready-made ones it can install" do
      restricted.clear
      fab_theme =
        Fabricate(
          :theme,
          name: "Mint Theme",
          remote_theme:
            RemoteTheme.create!(remote_url: "https://github.com/discourse/discourse-mint-theme"),
        )
      Fabricate(:theme, name: "Hidden component", component: true)
      draft = Fabricate(:theme, name: "Brand (draft)")
      AppearanceChange.create!(kind: :theme, name: "Brand", theme: draft, user: admin)
      replaced = Fabricate(:theme, name: "Logo (previous)")
      AppearanceChange.create!(
        kind: :theme,
        name: "Logo",
        theme: Fabricate(:theme, name: "Logo"),
        replaces_theme: replaced,
        activated_at: Time.zone.now,
        user: admin,
      )

      options = appearance_options(assistant.craft_prompt(context))

      expect(options).to include(
        "Current theme: #{Theme.find_default.name}.",
        "  - Mint Theme (theme_id #{fab_theme.id}). #{I18n.t("popular_themes.mint.description")} Preview: #{Discourse.base_url}/?preview_theme_id=#{fab_theme.id}",
        "  - Graceful (theme graceful). #{I18n.t("popular_themes.graceful.description")} Preview: https://discourse.theme-creator.io/theme/Discourse/graceful-theme",
        "offer the themes listed above first, before colors, fonts or styles",
      )
      expect(options).to include("  - Logo (theme_id")
      expect(options).not_to include(
        "(theme mint)",
        "Hidden component",
        "Brand (draft)",
        "Logo (previous)",
      )
    end

    it "lists only the themes the administrator can make the default" do
      Fabricate(:theme, name: "Locked theme")
      allow_any_instance_of(Guardian).to receive(:can_edit_theme?) do |_guardian, theme|
        theme.id.negative?
      end

      options = appearance_options(assistant.craft_prompt(context))

      expect(options).to include("(theme_id #{Theme.horizon_theme.id})")
      expect(options).not_to include("Locked theme", "(theme graceful)")
    end

    it "says when no appearance changes are available" do
      restricted << :appearance_authoring

      expect(DiscourseAi::Agents::AppearanceAuthoring.access_summary(admin)).to include(
        "No appearance changes are available: appearance_authoring needs an upgrade.",
      )
    end
  end

  describe "completion chaining" do
    fab!(:model) { Fabricate(:llm_model, name: "fake", provider: "fake") }

    before { prepare_ai_bot_fixtures(bots: [model]) }

    it "discovers a tool in one completion and queues a requested change in the next" do
      load Rails.root.join("plugins/discourse-ai/db/fixtures/agents/603_ai_agents.rb") # rubocop:disable Discourse/Plugins/UseRequireRelative
      configured_assistant = AiAgent.find(-39).class_instance.new
      bot = DiscourseAi::Agents::Bot.as(admin, agent: configured_assistant, model: model)
      private_context = private_conversation_context(admin)
      private_context.allow_tool_discovery = true
      private_context.messages = [{ type: :user, content: "Change the site title to New title" }]
      original_title = SiteSetting.title
      calls = [
        DiscourseAi::Completions::ToolCall.new(
          id: "discover",
          name: "tool_discovery",
          parameters: {
            queries: ["discourse_update_site_setting"],
          },
        ),
        DiscourseAi::Completions::ToolCall.new(
          id: "change",
          name: "discourse_update_site_setting",
          parameters: {
            setting_name: "title",
            value: "New title",
            reason: "Requested",
          },
        ),
      ]

      DiscourseAi::Completions::Llm.with_prepared_responses(calls) do |canned, _, prompts|
        expect { bot.reply(private_context) { |*args| } }.to change { AiToolAction.count }.by(1)

        expect(canned.completions).to eq(2)
        expect(prompts.first.tools.map(&:name)).not_to include("discourse_update_site_setting")
        expect(prompts.last.tools.map(&:name)).to include("discourse_update_site_setting")
        expect(prompts.last.messages.last[:content]).to include("pending_approval")
      end

      expect(SiteSetting.title).to eq(original_title)
      expect(AiToolAction.last.tool_name).to eq("discourse_update_site_setting")
    end
  end
end
