# frozen_string_literal: true

describe DiscourseTopicVoting::AgentTools::SetTopicVote do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2], refresh_auto_groups: true) }
  fab!(:category)
  fab!(:topic) { Fabricate(:topic, category:) }

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.topic_voting_enabled = true
    DiscourseTopicVoting::CategorySetting.create!(category:)
  end

  def invoke(params = nil, context: private_conversation_context(user), **kwargs)
    described_class.new(
      params || kwargs,
      bot_user: Discourse.system_user,
      llm: nil,
      context:,
    ).invoke
  end

  it "casts and removes a vote in a private conversation and refuses non-votable, closed, hidden, or PM topics" do
    ctx = private_conversation_context(user)
    expect(described_class.name).to eq("discourse_topic_voting_vote_set")
    expect(described_class.available_for_context?(ctx)).to eq(true)

    expect(invoke(topic_id: topic.id, voted: true, context: ctx)).to eq(
      topic_id: topic.id,
      voted: true,
    )
    expect(topic.reload.user_voted?(user)).to eq(true)

    expect(invoke(topic_id: topic.id, voted: false, context: ctx)).to eq(
      topic_id: topic.id,
      voted: false,
    )
    expect(topic.reload.user_voted?(user)).to eq(false)

    closed_topic = Fabricate(:topic, category:, closed: true)
    expect(invoke(topic_id: closed_topic.id, voted: true, context: ctx)).to eq(
      status: "error",
      error: I18n.t("topic_voting.errors.unable_to_change_vote"),
    )

    non_votable = Fabricate(:topic, category: Fabricate(:category))
    expect(invoke(topic_id: non_votable.id, voted: false, context: ctx)).to eq(
      status: "error",
      error: I18n.t("topic_voting.errors.unable_to_change_vote"),
    )

    hidden_topic = Fabricate(:topic, category: Fabricate(:private_category, group: Group[:staff]))
    expect(invoke(topic_id: hidden_topic.id, voted: true, context: ctx)).to eq(
      status: "error",
      error: I18n.t("mcp.errors.topic_not_found"),
    )

    pm = Fabricate(:private_message_topic, user:)
    expect(invoke(topic_id: pm.id, voted: false, context: ctx)).to eq(
      status: "error",
      error: I18n.t("mcp.errors.topic_not_found"),
    )
  end

  it "hides and refuses outside private conversations or when topic voting is disabled" do
    public_context = DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
    expect(described_class.available_for_context?(public_context)).to eq(false)
    expect(invoke(topic_id: topic.id, voted: true, context: public_context)).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )

    SiteSetting.topic_voting_enabled = false
    ctx = private_conversation_context(user)
    expect(described_class.available_for_context?(ctx)).to eq(false)
    expect(invoke(topic_id: topic.id, voted: true, context: ctx)).to eq(
      status: "error",
      error: I18n.t("invalid_access"),
    )
  end
end
