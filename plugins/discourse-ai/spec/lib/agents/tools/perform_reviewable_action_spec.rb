# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::PerformReviewableAction do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  fab!(:admin)

  include_context "with AI bot enabled"

  def tool(params = nil, user: admin, **kwargs)
    params ||= kwargs
    ctx = DiscourseAi::Agents::BotContext.new(user: user)
    described_class.new(params, bot_user: bot_user, llm: llm, context: ctx)
  end

  it "returns an error when user cannot see review queue" do
    regular_user = Fabricate(:user, trust_level: TrustLevel[0])
    result =
      tool(
        { reviewable_id: 1, action_id: "agree_and_keep", reason: "test" },
        user: regular_user,
      ).invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not allowed")
  end

  it "returns an error when reason is blank" do
    result = tool(reviewable_id: 1, action_id: "agree_and_keep", reason: " ").invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("reason")
  end

  it "returns an error when reviewable is not found" do
    result = tool(reviewable_id: -1, action_id: "agree_and_keep", reason: "test").invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not found")
  end

  context "with a flagged post" do
    fab!(:post)
    fab!(:flagged_reviewable) do
      ReviewableFlaggedPost.needs_review!(
        target: post,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
      )
    end

    it "returns an error for invalid action" do
      result =
        tool(
          reviewable_id: flagged_reviewable.id,
          action_id: "nonexistent_action",
          reason: "test",
        ).invoke

      expect(result[:status]).to eq("error")
      expect(result[:error]).to include("Invalid action")
    end

    it "keeps report runners from acting on a reviewable" do
      context =
        DiscourseAi::Agents::BotContext.new(
          user: Discourse.system_user,
          feature_name: "ai_report",
          allow_private_forum_reads: false,
        )
      action =
        described_class.new(
          { reviewable_id: flagged_reviewable.id, action_id: "agree_and_keep", reason: "Report" },
          bot_user: Discourse.system_user,
          llm:,
          context:,
        )

      expect(action.invoke).to include(status: "error")
      expect(flagged_reviewable.reload).to be_pending
    end

    it "successfully performs agree_and_keep" do
      result =
        tool(
          reviewable_id: flagged_reviewable.id,
          action_id: "agree_and_keep",
          reason: "Confirmed violation",
        ).invoke

      expect(result[:status]).to eq("success")
      expect(flagged_reviewable.reload.status).to eq("approved")
    end

    it "respects a claim made by someone other than the requesting moderator" do
      SiteSetting.reviewable_claiming = "optional"
      Fabricate(:reviewable_claimed_topic, topic: post.topic, user: bot_user)

      result =
        tool(
          reviewable_id: flagged_reviewable.id,
          action_id: "agree_and_keep",
          reason: "Confirmed violation",
        ).invoke

      expect(result[:error]).to eq(I18n.t("reviewables.user_claimed"))
      expect(flagged_reviewable.reload).to be_pending
      expect(flagged_reviewable.reviewable_notes).to be_empty
    end

    it "persists the reason as a reviewable note" do
      tool(
        reviewable_id: flagged_reviewable.id,
        action_id: "agree_and_keep",
        reason: "AI determined this violates policy",
      ).invoke

      note = flagged_reviewable.reviewable_notes.last
      expect(note).to be_present
      expect(note.content).to eq("AI determined this violates policy")
    end

    it "returns the note validation error without performing the action" do
      SiteSetting.max_mentions_per_post = 1
      agent_bot_user = Fabricate(:bot, trust_level: TrustLevel[4])
      ctx = DiscourseAi::Agents::BotContext.new(user: admin)

      result =
        described_class.new(
          {
            reviewable_id: flagged_reviewable.id,
            action_id: "agree_and_keep",
            reason: "Reported by @alice and @bob",
          },
          bot_user: agent_bot_user,
          llm: llm,
          context: ctx,
        ).invoke

      expect(result[:status]).to eq("error")
      expect(result[:error]).to eq(I18n.t("too_many_mentions", count: 1))
      expect(flagged_reviewable.reload.status).to eq("pending")
      expect(flagged_reviewable.reviewable_notes).to be_empty
    end

    it "successfully performs agree_and_hide" do
      PostActionCreator.inappropriate(Fabricate(:user, refresh_auto_groups: true), post)

      result =
        tool(
          reviewable_id: flagged_reviewable.id,
          action_id: "agree_and_hide",
          reason: "Hiding inappropriate content",
        ).invoke

      expect(result[:status]).to eq("success")
      expect(flagged_reviewable.reload.status).to eq("approved")
      expect(post.reload.hidden).to eq(true)
    end

    it "successfully performs disagree" do
      result =
        tool(
          reviewable_id: flagged_reviewable.id,
          action_id: "disagree",
          reason: "Post is fine",
        ).invoke

      expect(result[:status]).to eq("success")
      expect(flagged_reviewable.reload.status).to eq("rejected")
    end

    it "successfully performs ignore" do
      result =
        tool(
          reviewable_id: flagged_reviewable.id,
          action_id: "ignore_and_do_nothing",
          reason: "Not sure, deferring",
        ).invoke

      expect(result[:status]).to eq("success")
      expect(flagged_reviewable.reload.status).to eq("ignored")
    end
  end

  context "with a queued post" do
    fab!(:queued_reviewable) do
      Fabricate(
        :reviewable_queued_post_topic,
        created_by: Fabricate(:user),
        status: Reviewable.statuses[:pending],
      )
    end

    it "successfully approves a queued post" do
      result =
        tool(
          reviewable_id: queued_reviewable.id,
          action_id: "approve_post",
          reason: "Looks good",
        ).invoke

      expect(result[:status]).to eq("success")
      expect(queued_reviewable.reload.status).to eq("approved")
    end
  end

  context "with a queued AI tool action" do
    fab!(:ai_agent)
    fab!(:target_user, :user)
    fab!(:tool_action_reviewable) do
      tool_action =
        AiToolAction.create!(
          tool_name: "suspend_user",
          tool_parameters: {
            username: target_user.username,
            duration_days: 30,
            reason: "spam",
          },
          ai_agent: ai_agent,
          bot_user_id: bot_user.id,
        )

      ReviewableAiToolAction.needs_review!(
        target: tool_action,
        created_by: bot_user,
        reviewable_by_moderator: true,
        payload: {
          agent_name: ai_agent.name,
          reason: "spam",
        },
      )
    end

    it "does not approve an AI tool action on behalf of the staff invoker" do
      result =
        tool(
          reviewable_id: tool_action_reviewable.id,
          action_id: "approve",
          reason: "confirmed",
        ).invoke

      expect(result[:status]).to eq("error")
      expect(result[:error]).to include("not found")
      expect(tool_action_reviewable.reload.status).to eq("pending")
      expect(tool_action_reviewable.reviewable_notes).to be_empty
      expect(target_user.reload.suspended_till).to be_nil
    end

    it "does not reject an AI tool action on behalf of the staff invoker" do
      result =
        tool(
          reviewable_id: tool_action_reviewable.id,
          action_id: "reject",
          reason: "not needed",
        ).invoke

      expect(result[:status]).to eq("error")
      expect(result[:error]).to include("not found")
      expect(tool_action_reviewable.reload.status).to eq("pending")
      expect(tool_action_reviewable.reviewable_notes).to be_empty
    end
  end
end
