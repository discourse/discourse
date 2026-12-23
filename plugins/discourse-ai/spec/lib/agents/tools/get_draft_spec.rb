# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetDraft do
  fab!(:user)

  before { enable_current_plugin }

  def tool_for(draft_key)
    described_class.new(
      { draft_key: },
      bot_user: Discourse.system_user,
      llm: nil,
      context: private_conversation_context(user),
    )
  end

  it "reads the requester's own draft but not a private message draft" do
    other_pm_key = "topic_#{Fabricate(:private_message_topic).id}"
    Draft.set(user, Draft::NEW_TOPIC, 0, { title: "My idea", reply: "Some text" }.to_json)
    Draft.set(Fabricate(:user), other_pm_key, 0, { reply: "Someone else's text" }.to_json)
    Draft.set(user, "pm_draft", 0, { reply: "Secret", action: "privateMessage" }.to_json)

    expect(described_class.name).to eq("discourse_get_draft")
    expect(tool_for(Draft::NEW_TOPIC).invoke).to include(
      found: true,
      data: include(title: "My idea", reply: "Some text"),
    )
    # another user's draft on a PM topic must not reveal that the topic is a PM
    expect(tool_for(other_pm_key).invoke).to eq(draft_key: other_pm_key, found: false)
    Draft.set(user, other_pm_key, 0, { reply: "My PM reply" }.to_json)
    expect(tool_for(other_pm_key).invoke).to include(status: "error")
    expect(tool_for("pm_draft").invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_draft.errors.private_message_draft"),
    )
  end
end
