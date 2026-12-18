# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetCurrentUser do
  fab!(:user)

  before { enable_current_plugin }

  def tool_for(user)
    described_class.new(
      {},
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "identifies the requester, not the bot, under the MCP tool's name" do
    expect(described_class.name).to eq("discourse_current_user_get")
    expect(tool_for(user).invoke).to eq(
      id: user.id,
      username: user.username,
      name: user.name,
      trust_level: user.trust_level,
      admin: false,
      moderator: false,
    )

    SiteSetting.enable_names = false
    expect(tool_for(user).invoke).to include(username: user.username, name: nil)
  end

  it "refuses when there is no signed-in requester" do
    expect(described_class.available_for_context?(DiscourseAi::Agents::BotContext.new)).to eq(false)
    expect(tool_for(nil).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_current_user.errors.not_allowed"),
    )
  end
end
