# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ListReviewables do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  fab!(:admin)
  fab!(:conversation) do
    Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
  end

  include_context "with AI bot enabled"

  def tool(params = nil, user: admin, topic: conversation, **kwargs)
    params ||= kwargs
    ctx = DiscourseAi::Agents::BotContext.new(user:, topic:)
    described_class.new(params, bot_user: bot_user, llm: llm, context: ctx)
  end

  it "returns an error when user cannot see review queue" do
    regular_user = Fabricate(:user, trust_level: TrustLevel[0])
    result = tool({}, user: regular_user).invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not allowed")
  end

  it "returns empty result when no reviewables exist" do
    result = tool({}).invoke

    expect(result[:status]).to eq("success")
    expect(result[:reviewables]).to eq([])
  end

  context "with pending reviewables" do
    fab!(:post)
    fab!(:flagged_reviewable) do
      ReviewableFlaggedPost.needs_review!(
        target: post,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
      )
    end

    it "lists pending reviewables" do
      result = tool({}).invoke

      expect(result[:status]).to eq("success")
      expect(result[:reviewables].size).to eq(1)

      item = result[:reviewables].first
      expect(item[:id]).to eq(flagged_reviewable.id)
      expect(item[:type]).to eq("ReviewableFlaggedPost")
      expect(item[:status]).to eq("pending")
      expect(item[:post_id]).to eq(post.id)
    end

    it "restricts moderation notes to private conversations or explicit automation" do
      note = flagged_reviewable.reviewable_notes.create!(user: admin, content: "Earlier judgment")

      expect(tool({}, topic: post.topic).invoke).to include(status: "error")
      expect(tool({}).invoke.dig(:reviewables, 0, :notes, 0, :id)).to eq(note.id)

      context =
        DiscourseAi::Agents::BotContext.new(
          user: admin,
          post: post,
          feature_name: "automation - Queue triage",
          feature_context: {
            automation_id: 1,
          },
        )
      result = described_class.new({}, bot_user: bot_user, llm: llm, context:).invoke
      expect(result.dig(:reviewables, 0, :notes, 0, :id)).to eq(note.id)
    end

    it "keeps moderation items out of reports with public visibility" do
      context =
        DiscourseAi::Agents::BotContext.new(
          user: Discourse.system_user,
          feature_name: "ai_report",
          allow_private_forum_reads: false,
        )

      result = described_class.new({}, bot_user:, llm:, context:).invoke

      expect(result).to eq(
        status: "error",
        error: I18n.t("discourse_ai.ai_bot.list_reviewables.errors.not_allowed"),
      )
    end

    it "includes the content and title of deleted posts and topics" do
      topic = post.topic
      post_reviewable =
        ReviewablePost.needs_review!(
          target: post,
          created_by: Discourse.system_user,
          reviewable_by_moderator: true,
        )
      post.trash!
      topic.trash!

      result = tool({}).invoke

      [flagged_reviewable, post_reviewable].each do |reviewable|
        item = result[:reviewables].find { |entry| entry[:id] == reviewable.id }
        expect(item[:post_excerpt]).to be_present
        expect(item[:topic_title]).to eq(topic.title)
      end
    end

    it "filters by type" do
      result = tool(type: "ReviewableUser").invoke

      expect(result[:status]).to eq("success")
      expect(result[:reviewables]).to be_empty
    end

    it "returns error for invalid type" do
      result = tool(type: "InvalidType").invoke

      expect(result[:status]).to eq("error")
      expect(result[:error]).to include("Invalid")
    end

    it "returns error for invalid status" do
      result = tool(status: "bogus").invoke

      expect(result[:status]).to eq("error")
      expect(result[:error]).to include("Invalid status")
    end

    it "filters by min_hours_old" do
      flagged_reviewable.update!(created_at: 5.hours.ago)

      result = tool(min_hours_old: 3).invoke
      expect(result[:reviewables].size).to eq(1)

      result = tool(min_hours_old: 10).invoke
      expect(result[:reviewables]).to be_empty
    end

    it "filters by max_hours_old" do
      flagged_reviewable.update!(created_at: 5.hours.ago)

      result = tool(max_hours_old: 10).invoke
      expect(result[:reviewables].size).to eq(1)

      result = tool(max_hours_old: 3).invoke
      expect(result[:reviewables]).to be_empty
    end

    it "includes available actions" do
      result = tool({}).invoke

      item = result[:reviewables].first
      expect(item[:available_actions]).to be_present
      expect(item[:available_actions]).to include("agree_and_hide")
    end

    it "includes score details" do
      flagged_reviewable.add_score(
        Discourse.system_user,
        ReviewableScore.types[:needs_approval],
        reason: "test reason",
        force_review: true,
      )

      result = tool({}).invoke

      item = result[:reviewables].first
      expect(item[:scores]).to be_present
      expect(item[:scores].first[:user]).to eq("system")
    end

    it "includes existing notes" do
      flagged_reviewable.reviewable_notes.create!(user: admin, content: "Earlier judgment")

      result = tool({}).invoke

      item = result[:reviewables].first
      expect(item[:notes].size).to eq(1)
      expect(item[:notes].first[:content]).to eq("Earlier judgment")
      expect(item[:notes].first[:user]).to eq(admin.username)
    end

    it "filters out items with notes when has_notes is false" do
      result = tool(has_notes: false).invoke
      expect(result[:reviewables].size).to eq(1)

      flagged_reviewable.reviewable_notes.create!(user: admin, content: "Reviewed")

      result = tool(has_notes: false).invoke
      expect(result[:reviewables]).to be_empty
    end

    it "returns only items with notes when has_notes is true" do
      result = tool(has_notes: true).invoke
      expect(result[:reviewables]).to be_empty

      flagged_reviewable.reviewable_notes.create!(user: admin, content: "Reviewed")

      result = tool(has_notes: true).invoke
      expect(result[:reviewables].size).to eq(1)
    end
  end
end
