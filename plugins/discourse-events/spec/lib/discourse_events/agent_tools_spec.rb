# frozen_string_literal: true

describe DiscourseEvents::AgentTools::ListEvents do
  fab!(:user)
  fab!(:group)
  fab!(:public_event, :event)
  fab!(:private_category_event) { Fabricate(:private_event, group:) }
  fab!(:private_message_event) do
    Fabricate(:event, post: Fabricate(:private_message_post, recipient: user))
  end

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    group.add(user)
  end

  def event_ids(agent_options = {})
    described_class.new(
      {},
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options:,
      context: DiscourseAi::Agents::BotContext.new(user:),
    ).invoke[
      :events
    ].pluck(:id)
  end

  it "lists public events by default and the requester's events with read private, never PM events" do
    expect(described_class.name).to eq("discourse_calendar_event_list")
    expect(event_ids).to contain_exactly(public_event.id)
    expect(event_ids("read_private" => true)).to contain_exactly(
      public_event.id,
      private_category_event.id,
    )
  end
end
