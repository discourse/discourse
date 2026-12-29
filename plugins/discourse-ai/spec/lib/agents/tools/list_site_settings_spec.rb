# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListSiteSettings do
  fab!(:admin)
  fab!(:moderator)

  before { enable_current_plugin }

  def tool_for(user, parameters = { names: %w[title] })
    described_class.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      context: private_conversation_context(user),
    )
  end

  it "lists site settings for administrators only" do
    SiteSetting.title = "猫 forum"

    expect(described_class.name).to eq("discourse_list_site_settings")
    expect(described_class.available_for_context?(private_conversation_context(admin))).to eq(true)
    expect(tool_for(admin).invoke[:site_settings]).to contain_exactly(
      include(setting: "title", value: "猫 forum"),
    )

    expect(described_class.available_for_context?(private_conversation_context(moderator))).to eq(
      false,
    )
    expect(tool_for(moderator).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.list_site_settings.errors.not_allowed"),
    )
  end
end
