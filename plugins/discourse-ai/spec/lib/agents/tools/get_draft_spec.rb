# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetDraft do
  fab!(:user)

  before { enable_current_plugin }

  def private_context
    topic = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
  end

  def tool_for(draft_key, context: private_context)
    described_class.new({ draft_key: }, bot_user: Discourse.system_user, llm: nil, context:)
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

  it "refuses in a public topic, where other people would read the draft" do
    public_context =
      DiscourseAi::Agents::BotContext.new(user:, topic: Fabricate(:topic, user:), messages: [])

    expect(described_class.available_for_context?(public_context)).to eq(false)
    expect(tool_for(Draft::NEW_TOPIC, context: public_context).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_draft.errors.private_conversation_required"),
    )
  end
end
