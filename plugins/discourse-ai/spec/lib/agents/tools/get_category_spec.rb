# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetCategory do
  fab!(:admin)
  fab!(:category_with_definition)
  fab!(:topic) { Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user) }

  def tool(context, category: category_with_definition)
    described_class.new(
      { category_id: category.id },
      bot_user: Discourse.system_user,
      llm: nil,
      context:,
    )
  end

  it "returns category details only to a category manager in their private conversation" do
    SiteSetting.mcp_server_enabled = false
    category_with_definition.update!(description: "A **category** for 猫")
    context = DiscourseAi::Agents::BotContext.new(user: admin, topic:)

    expect(tool(context).invoke[:category]).to include(
      id: category_with_definition.id,
      name: category_with_definition.name,
      description: "A **category** for 猫",
      can_delete: true,
    )

    topic.allowed_users << Fabricate(:user)

    expect(described_class.available_for_context?(context)).to eq(false)
    expect(tool(context).invoke).to include(status: "error")
  end

  it "hides categories outside the administrator's visibility even when they could edit them" do
    SiteSetting.suppress_secured_categories_from_admin = true
    private_category = Fabricate(:private_category, group: Fabricate(:group))
    context = DiscourseAi::Agents::BotContext.new(user: admin, topic:)

    expect(tool(context).invoke[:category]).to include(id: category_with_definition.id)
    expect(tool(context, category: private_category).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_category.errors.not_found"),
    )
  end
end
