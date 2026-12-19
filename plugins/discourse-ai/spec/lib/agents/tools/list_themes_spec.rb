# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListThemes do
  fab!(:admin)
  fab!(:user)
  fab!(:theme) { Fabricate(:theme, name: "Agent theme 猫") }
  fab!(:other_theme, :theme)

  def tool(klass, user, parameters = {})
    klass.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "lists and reads themes under the MCP tools' names for administrators only" do
    get_theme = DiscourseAi::Agents::Tools::GetTheme

    expect([described_class.name, get_theme.name]).to eq(
      %w[discourse_list_themes discourse_get_theme],
    )
    expect(tool(described_class, admin).invoke[:themes]).to include(
      include(id: theme.id, name: theme.name),
    )
    expect(tool(described_class, admin, { limit: 1 }).invoke).to include(
      has_more: true,
      next_offset: 1,
    )
    expect(tool(get_theme, admin, { theme_id: theme.id }).invoke[:theme]).to include(id: theme.id)
    expect(tool(get_theme, admin, { theme_id: theme.id + 1000 }).invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.theme_not_found"),
    )

    member = DiscourseAi::Agents::BotContext.new(user:)
    expect(described_class.available_for_context?(member)).to eq(false)
    expect(tool(get_theme, user, { theme_id: theme.id }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.themes.errors.not_allowed"),
    )
  end
end
