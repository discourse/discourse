# frozen_string_literal: true

RSpec.describe DiscourseAi::AiModeration::ReviewableSuggestionsController do
  fab!(:moderator)
  fab!(:decision_model)
  fab!(:flagged_post, :post)
  fab!(:reviewable) do
    PostActionCreator.create(
      Fabricate(:user, trust_level: TrustLevel[3]),
      flagged_post,
      :inappropriate,
    ).reviewable
  end

  before do
    enable_current_plugin
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    SiteSetting.reviewable_claiming = "disabled"
  end

  def suggest(action_name, target: reviewable)
    AiReviewableSuggestion.create!(
      reviewable: target,
      decision_model:,
      action_name:,
      confidence: 0.96,
    )
  end

  describe "#index" do
    it "denies users who are not staff" do
      suggest("post-agree_and_hide")
      sign_in(Fabricate(:user))

      get "/review/bulk.json"

      expect(response.status).to eq(403)
    end

    it "denies staff when suggestions are disabled" do
      SiteSetting.ai_reviewable_action_suggestions_enabled = false
      sign_in(moderator)

      get "/review/bulk.json"

      expect(response.status).to eq(403)
    end

    it "lists pending items with the action that would be applied" do
      suggest("post-agree_and_hide")
      waiting = Fabricate(:reviewable_flagged_post)
      sign_in(moderator)

      get "/review/bulk.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["total"]).to eq(2)
      expect(response.parsed_body["summary"]).to include("scanned" => 1, "total" => 2)
      expect(response.parsed_body["suggestions"]).to contain_exactly(
        a_hash_including(
          "id" => waiting.id,
          "assessment" => {
            "outcome" => "waiting",
          },
          "action" => nil,
        ),
        a_hash_including(
          "id" => reviewable.id,
          "type" => "ReviewableFlaggedPost",
          "version" => reviewable.version,
          "title" => flagged_post.topic.title,
          "excerpt" => flagged_post.raw,
          "username" => flagged_post.user.username,
          "assessment" => a_hash_including("outcome" => "other", "confidence" => 0.96),
          "action" => {
            "server_action" => "agree_and_hide",
            "label" => I18n.t("reviewables.actions.agree_and_hide.title"),
            "destructive" => true,
          },
        ),
      )
      expect(response.parsed_body["suggestions"].pluck("blocked_reason")).to all(be_nil)
    end

    it "omits handled items and blocks unavailable actions" do
      suggest("obsolete")
      handled = Fabricate(:reviewable_flagged_post, status: Reviewable.statuses[:approved])
      suggest("post-agree_and_hide", target: handled)
      sign_in(moderator)

      get "/review/bulk.json"

      expect(response.parsed_body["suggestions"].sole).to include(
        "id" => reviewable.id,
        "blocked_reason" => "unavailable",
        "action" => nil,
      )
    end

    it "shows refusals and weak results without actions, and re-evaluates the threshold" do
      refused = Fabricate(:reviewable_flagged_post)
      AiReviewableSuggestion.create!(
        reviewable: refused,
        decision_model:,
        action_name: nil,
        confidence: nil,
      )
      low_confidence =
        AiReviewableSuggestion.create!(
          reviewable:,
          decision_model:,
          action_name: "post-agree_and_hide",
          confidence: 0.75,
        )
      sign_in(moderator)

      get "/review/bulk.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["summary"]["counts"]["uncertain"]).to eq(2)
      expect(response.parsed_body["suggestions"].pluck("action")).to eq([nil, nil])

      get "/review.json"
      expect(response.status).to eq(200)
      expect(
        response.parsed_body["reviewables"].map { |item| item["ai_suggested_action_name"] },
      ).to all(be_nil)

      SiteSetting.ai_reviewable_action_min_confidence = 0.75

      get "/review/bulk.json", params: { outcome: "other" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["total"]).to eq(1)
      expect(response.parsed_body["suggestions"].map { |item| item["id"] }).to contain_exactly(
        low_confidence.reviewable_id,
      )

      get "/review.json", params: { additional_filters: { ai_outcome: "other" }.to_json }
      expect(response.status).to eq(200)
      returned = response.parsed_body["reviewables"].sole
      expect(returned["id"]).to eq(reviewable.id)
      expect(returned["ai_suggested_action_name"]).to eq("post-agree_and_hide")
    end

    it "filters the whole visible queue before paging and never selects private content" do
      sign_in(Fabricate(:admin))
      private_item = Fabricate(:reviewable_flagged_post, topic: Fabricate(:private_message_topic))
      suggest("post-agree_and_hide", target: private_item)
      queued = {
        type: "ReviewableQueuedPost",
        created_by_id: moderator.id,
        force_review: true,
        score: 100,
      }
      Reviewable.insert_all!(Array.new(101) { queued.dup })

      get "/review/bulk.json", params: { outcome: "other" }
      expect(response.parsed_body["summary"]).to include("total" => 103, "scanned" => 1)
      expect(response.parsed_body["suggestions"].sole).to include(
        "id" => private_item.id,
        "blocked_reason" => "private",
      )
      get "/review/bulk.json", params: { outcome: "waiting", page: 3 }
      expect(response.parsed_body["suggestions"].size).to eq(2)
    end

    it "blocks actions that need input from the moderator" do
      suggest("post-agree_and_edit")
      sign_in(moderator)

      get "/review/bulk.json"

      expect(response.parsed_body["suggestions"].first["blocked_reason"]).to eq("needs_input")
    end

    it "blocks unclaimed topics when claiming is required" do
      SiteSetting.reviewable_claiming = "required"
      suggest("post-agree_and_hide")
      sign_in(moderator)

      get "/review/bulk.json"

      expect(response.parsed_body["suggestions"].first["blocked_reason"]).to eq("must_claim")
    end

    it "blocks topics claimed by another user" do
      SiteSetting.reviewable_claiming = "optional"
      suggest("post-agree_and_hide")
      ReviewableClaimedTopic.create!(topic_id: reviewable.topic_id, user: Fabricate(:admin))
      sign_in(moderator)

      get "/review/bulk.json"

      expect(response.parsed_body["suggestions"].first["blocked_reason"]).to eq("claimed_by_other")
    end
  end

  describe "applying a suggestion" do
    before { sign_in(moderator) }

    it "keeps a new moderator silence and leaves the selected post pending" do
      item = Fabricate(:reviewable_queued_post_topic, force_review: true)
      suggest("approve_post", target: item)
      get "/review/bulk.json", params: { outcome: "other" }
      row = response.parsed_body["suggestions"].sole
      expect(row["blocked_reason"]).to be_nil
      author = item.target_user
      UserSilencer.silence(author, moderator, reason: "Unrelated conduct", keep_posts: true)

      put "/review/#{item.id}/perform/approve_post.json",
          params: {
            version: row["version"],
            ai_suggestion_id: row.fetch("suggestion_id"),
          }

      expect(response.status).to eq(409)
      expect(author.reload).to be_silenced
      expect(item.reload).to be_pending
    end

    it "only lifts an associated automatic silence when the moderator saw that effect" do
      item = Fabricate(:reviewable_queued_post_topic, force_review: true)
      suggestion = suggest("approve_post", target: item)
      author = item.target_user
      UserSilencer.silence(
        author,
        Discourse.system_user,
        reviewable_id: item.id,
        reason: "Automatic hold",
      )
      path = "/review/#{item.id}/perform/approve_post.json"
      params = { version: item.version, ai_suggestion_id: suggestion.id }

      put path, params: params
      expect(response.status).to eq(409)
      expect(author.reload).to be_silenced
      put path, params: params.merge(ai_lifts_silence: true)
      expect(response.status).to eq(200)
      expect(author.reload).not_to be_silenced
    end

    it "rejects an obsolete selection even if the current suggestion has the same action" do
      previous = suggest("post-disagree")
      SiteSetting.ai_reviewable_action_suggestions_enabled = false
      PostActionCreator.create(Fabricate(:trust_level_2), flagged_post, :spam)
      SiteSetting.ai_reviewable_action_suggestions_enabled = true
      expect(reviewable.reload.ai_reviewable_suggestion).to be_nil
      current = suggest("post-disagree")
      path = "/review/#{reviewable.id}/perform/disagree.json"

      put path, params: { version: reviewable.version, ai_suggestion_id: previous.id }
      expect(response.status).to eq(409)
      put path, params: { version: reviewable.version, ai_suggestion_id: current.id }
      expect(response.status).to eq(200)
      expect(reviewable.reload).to be_rejected
    end

    it "rejects an open shortcut after an edit made while the plugin was disabled" do
      suggestion = suggest("post-agree_and_hide")
      SiteSetting.discourse_ai_enabled = false
      flagged_post.revise(moderator, raw: "The original reported text has been replaced.")
      SiteSetting.discourse_ai_enabled = true

      put "/review/#{reviewable.id}/perform/agree_and_hide.json",
          params: {
            version: reviewable.version,
            ai_inline_suggestion_id: suggestion.id,
          }

      expect(response.status).to eq(409)
      expect(reviewable.reload.ai_reviewable_suggestion).to be_nil
      expect(flagged_post.reload).not_to be_hidden
    end
  end

  describe "#scan" do
    it "only lets admins pause and request a new assessment of uncertain pending items" do
      Jobs.run_later!
      SiteSetting.ai_reviewable_action_decision_model = decision_model.id.to_s
      confident = suggest("post-agree_and_hide")
      unsure = suggest(nil, target: Fabricate(:reviewable_queued_post))
      waiting = Fabricate(:reviewable_queued_post)
      sign_in(moderator)
      post "/review/bulk/scan.json", params: { operation: "rescan" }
      expect(response.status).to eq(403)
      expect(AiReviewableSuggestion.exists?(unsure.id)).to eq(true)

      sign_in(Fabricate(:admin))
      post "/review/bulk/scan.json", params: { operation: "pause" }
      expect(response.status).to eq(204)
      get "/review/bulk/summary.json"
      expect(response.parsed_body["paused"]).to eq(true)

      post "/review/bulk/scan.json", params: { operation: "rescan" }
      expect(response.status).to eq(204)
      backfill = Jobs::ReviewableSuggestionsBackfill
      args = backfill.jobs.last.fetch("args").sole.symbolize_keys
      DiscourseAi::Decisions.with_canned_answers(action: "approve_post") do |canned|
        2.times { backfill.new.execute(args) }
        expect(canned.calls.size).to eq(1)
      end
      expect(backfill.paused?).to eq(true)
      expect(AiReviewableSuggestion.exists?(confident.id)).to eq(true)
      expect(unsure.reviewable.reload.ai_reviewable_suggestion.action_name).to eq("approve_post")
      expect(waiting.reload.ai_reviewable_suggestion).to be_nil
      expect(Reviewable.pending.count).to eq(3)
    end
  end
end
