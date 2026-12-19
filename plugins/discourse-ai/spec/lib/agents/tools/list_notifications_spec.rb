# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListNotifications do
  fab!(:user)

  before { enable_current_plugin }

  def private_context
    topic = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
  end

  def tool_for(context)
    described_class.new({}, bot_user: Discourse.system_user, llm: nil, context:)
  end

  it "lists the requester's own notifications without private messages" do
    notification = Fabricate(:notification, user:)
    Fabricate(:notification)
    message = Fabricate(:private_message_topic, user:)
    Fabricate(:private_message_notification, user:, topic: message)

    expect(described_class.name).to eq("discourse_notification_list")
    expect(described_class.available_for_context?(private_context)).to eq(true)
    expect(tool_for(private_context).invoke[:notifications]).to contain_exactly(
      include(id: notification.id),
    )
  end

  it "refuses in a public topic, where other people would read the notifications" do
    public_context =
      DiscourseAi::Agents::BotContext.new(user:, topic: Fabricate(:topic, user:), messages: [])

    expect(described_class.available_for_context?(public_context)).to eq(false)
    expect(tool_for(public_context).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.list_notifications.errors.private_conversation_required"),
    )
  end
end
