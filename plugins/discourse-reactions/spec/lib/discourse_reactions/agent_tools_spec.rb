# frozen_string_literal: true

describe DiscourseReactions::AgentTools::SetPostReaction do
  fab!(:user)
  fab!(:post)

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.discourse_reactions_enabled = true
    SiteSetting.discourse_reactions_enabled_reactions = "laughing"
  end

  def invoke(params = nil, actor: user, **kwargs)
    context = DiscourseAi::Agents::BotContext.new(user: actor, messages: [])
    described_class.new(
      params || kwargs,
      bot_user: Discourse.system_user,
      llm: nil,
      context:,
    ).invoke
  end

  it "adds and removes a reaction on a non-PM post and refuses PM posts or disabled reactions" do
    expect(described_class.name).to eq("discourse_reactions_post_reaction_set")
    expect(
      described_class.available_for_context?(
        DiscourseAi::Agents::BotContext.new(user:, messages: []),
      ),
    ).to eq(true)

    expect(invoke(post_id: post.id, reaction: "laughing")).to eq(
      post_id: post.id,
      reaction: "laughing",
    )
    expect(DiscourseReactions::ReactionManager.reaction_value_for(user:, post:)).to eq("laughing")

    expect(invoke(post_id: post.id, reaction: "laughing")).to eq(
      post_id: post.id,
      reaction: "laughing",
    )
    expect(DiscourseReactions::ReactionManager.reaction_value_for(user:, post:)).to be_nil

    expect(invoke(post_id: post.id, reaction: "disabled-reaction")).to include(status: "error")

    pm = Fabricate(:private_message_topic, user:)
    pm_post = Fabricate(:post, topic: pm, user: Fabricate(:user))
    expect(invoke(post_id: pm_post.id, reaction: "laughing")).to eq(
      status: "error",
      error: I18n.t("mcp.errors.post_not_found"),
    )
  end

  it "hides and refuses when reactions are disabled or the requester is not human" do
    system_context = DiscourseAi::Agents::BotContext.new(user: Discourse.system_user, messages: [])
    expect(described_class.available_for_context?(system_context)).to eq(false)
    expect(invoke({ post_id: post.id, reaction: "laughing" }, actor: Discourse.system_user)).to eq(
      status: "error",
      error: I18n.t("invalid_access"),
    )

    SiteSetting.discourse_reactions_enabled = false
    expect(
      described_class.available_for_context?(
        DiscourseAi::Agents::BotContext.new(user:, messages: []),
      ),
    ).to eq(false)
    expect(invoke(post_id: post.id, reaction: "laughing")).to eq(
      status: "error",
      error: I18n.t("invalid_access"),
    )
  end
end
