# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetReviewable do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)
  fab!(:reviewable, :reviewable_flagged_post)
  fab!(:pm_reviewable) do
    Fabricate(:reviewable_flagged_post, topic: Fabricate(:private_message_topic))
  end

  let(:tools) do
    [
      DiscourseAi::Agents::Tools::GetReviewQueueCount,
      described_class,
      DiscourseAi::Agents::Tools::GetPostRevision,
      DiscourseAi::Agents::Tools::GetUserModerationSummary,
    ]
  end

  def tool(klass, user, parameters = {})
    klass.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "reads the review queue for people who can review" do
    count, _, revision, summary = tools
    post = reviewable.target
    SiteSetting.editing_grace_period = 0
    PostRevisor.new(post).revise!(post.user, raw: "A revised post about 猫 cats")

    expect(tools.map { _1.signature[:name] }).to eq(
      %w[
        discourse_get_review_queue_count
        discourse_get_reviewable
        discourse_get_post_revision
        discourse_get_user_moderation_summary
      ],
    )
    expect(
      tools.map { _1.available_for_context?(DiscourseAi::Agents::BotContext.new(user: moderator)) },
    ).to all(eq(true))
    expect(tool(described_class, moderator, { reviewable_id: reviewable.id }).invoke).to include(
      reviewable: include(id: reviewable.id),
    )
    expect(tool(revision, moderator, { post_id: post.id }).invoke).to include(
      post_id: post.id,
      current_revision: 2,
    )
    expect(tool(summary, moderator, { username: post.user.username }).invoke).to include(
      username: post.user.username,
    )
    expect(tool(count, moderator).invoke[:count]).to eq(1)
  end

  it "leaves out items and revisions about private messages" do
    pm_post = pm_reviewable.target

    expect(tool(described_class, moderator, { reviewable_id: pm_reviewable.id }).invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.reviewable_not_found"),
    )
    # an admin can see the private message, so only the agent's own rule leaves it out
    expect(
      tool(DiscourseAi::Agents::Tools::GetPostRevision, admin, { post_id: pm_post.id }).invoke,
    ).to eq(status: "error", error: I18n.t("mcp.errors.post_not_found"))
  end

  it "is not offered to people who can't use the review queue" do
    member = DiscourseAi::Agents::BotContext.new(user:)

    expect(tools.map { _1.available_for_context?(member) }).to all(eq(false))
    expect(tool(tools.first, user).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"),
    )
  end
end
