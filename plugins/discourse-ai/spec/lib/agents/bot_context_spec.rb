# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::BotContext do
  fab!(:admin)

  before { enable_current_plugin }

  it "keeps the requester but gives public access only in a shared conversation" do
    context =
      described_class.new(
        user: admin,
        guardian: admin.guardian,
        forum_read_guardian: admin.guardian,
      )
    context.shared_conversation = true

    expect(context).to have_attributes(user: nil, forum_read_guardian: nil, requester: admin)
    expect(context.guardian).to be_anonymous
  end
end
