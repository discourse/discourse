# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetSetupGuide do
  fab!(:admin)
  fab!(:user)
  fab!(:ai_agent) { Fabricate(:ai_agent, tools: [["GetSetupGuide", {}, false]]) }

  before { enable_current_plugin }

  def tool_for(user)
    described_class.new(
      {},
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
      agent: ai_agent.class_instance.new,
    )
  end

  it "gives administrators the whole guide with the agent's own tools, without an MCP onboarding step" do
    SiteSetting.enable_site_owner_onboarding = true

    result = tool_for(admin).invoke

    expect(described_class.name).to eq("discourse_get_setup_guide")
    expect(result[:guide]).to start_with("# Set up this Discourse community")
    expect(result[:site]).to include(:default_theme, :color_palettes, :categories, :seeded_topics)
    expect(result[:site][:tools]).to eq(["discourse_get_setup_guide"])
    expect(
      UserHistory.where(action: UserHistory.actions[:admin_onboarding_step_completed]),
    ).to be_empty

    member = DiscourseAi::Agents::BotContext.new(user:)
    expect(described_class.available_for_context?(member)).to eq(false)
    expect(tool_for(user).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_setup_guide.errors.not_allowed"),
    )
  end
end
