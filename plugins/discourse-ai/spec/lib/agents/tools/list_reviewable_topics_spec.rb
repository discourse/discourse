# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListReviewableTopics do
  fab!(:admin)
  fab!(:user)
  fab!(:reviewable, :reviewable_flagged_post)
  fab!(:pm_reviewable) do
    Fabricate(:reviewable_flagged_post, topic: Fabricate(:private_message_topic))
  end

  before { enable_current_plugin }

  def tool_for(user, parameters = {})
    described_class.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "lists review queue topics for reviewers, leaving out private messages" do
    expect(described_class.signature[:name]).to eq("discourse_list_reviewable_topics")
    expect(
      described_class.available_for_context?(DiscourseAi::Agents::BotContext.new(user: admin)),
    ).to eq(true)

    with_private_messages =
      described_class.mcp_tool.implementation.list!(
        guardian: admin.guardian,
        private_messages: true,
      )
    expect(with_private_messages[:topics].pluck(:id)).to contain_exactly(
      reviewable.topic_id,
      pm_reviewable.topic_id,
    )

    result = tool_for(admin).invoke
    expect(result[:topics].pluck(:id)).to eq([reviewable.topic_id])
    expect(result[:meta]).to include(total: 1)
    expect(tool_for(admin, { offset: 1, limit: 1 }).invoke[:meta]).to include(
      offset: 1,
      limit: 1,
      returned: 0,
    )
    expect(tool_for(admin, { limit: 0 }).invoke[:status]).to eq("error")
  end

  it "refuses people who can't use the review queue" do
    expect(
      described_class.available_for_context?(DiscourseAi::Agents::BotContext.new(user:)),
    ).to eq(false)
    expect(tool_for(user).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"),
    )
  end
end
