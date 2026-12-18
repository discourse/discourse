# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListReports do
  fab!(:moderator)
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

  it "lists reports under the MCP tool's name for staff only" do
    expect(described_class.name).to eq("discourse_list_reports")
    staff = DiscourseAi::Agents::BotContext.new(user: moderator)
    expect(described_class.available_for_context?(staff)).to eq(true)
    expect(tool_for(moderator).invoke[:reports]).to include(include(type: "signups"))

    member = DiscourseAi::Agents::BotContext.new(user:)
    expect(described_class.available_for_context?(member)).to eq(false)
    expect(tool_for(user).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.list_reports.errors.not_allowed"),
    )
  end
end
