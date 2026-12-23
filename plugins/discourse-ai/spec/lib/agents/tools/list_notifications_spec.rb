# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListNotifications do
  fab!(:user)

  before { enable_current_plugin }

  def tool_for(context)
    described_class.new({}, bot_user: Discourse.system_user, llm: nil, context:)
  end

  it "lists the requester's own notifications without private messages" do
    notification = Fabricate(:notification, user:)
    Fabricate(:notification)
    message = Fabricate(:private_message_topic, user:)
    Fabricate(:private_message_notification, user:, topic: message)

    expect(described_class.name).to eq("discourse_notification_list")
    expect(described_class.available_for_context?(private_conversation_context(user))).to eq(true)
    expect(tool_for(private_conversation_context(user)).invoke[:notifications]).to contain_exactly(
      include(id: notification.id),
    )
  end
end
