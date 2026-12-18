# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetSourceVersion do
  fab!(:admin)
  fab!(:user)

  def tool_for(user)
    described_class.new(
      {},
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "reports the source version under the MCP tool's name to administrators only" do
    admin_context = DiscourseAi::Agents::BotContext.new(user: admin)
    member_context = DiscourseAi::Agents::BotContext.new(user:)

    expect(described_class.signature[:name]).to eq("discourse_source_version")
    expect(described_class.available_for_context?(admin_context)).to eq(true)
    expect(tool_for(admin).invoke[:source]).to include(site_version: Discourse::VERSION::STRING)

    expect(described_class.available_for_context?(member_context)).to eq(false)
    expect(tool_for(user).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_source_version.errors.not_allowed"),
    )
  end
end
