# frozen_string_literal: true

RSpec.describe DiscourseAi::AiModeration::ReviewableSuggestionsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:author, :user)
  fab!(:flagger, :trust_level_3)
  fab!(:other_user, :trust_level_3)
  fab!(:decision_model)
  fab!(:topic) { Fabricate(:topic, user: author) }
  fab!(:flagged_post) { Fabricate(:post, topic:, user: author) }
  fab!(:reviewable) { PostActionCreator.create(flagger, flagged_post, :inappropriate).reviewable }

  before do
    enable_current_plugin
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    SiteSetting.reviewable_claiming = "disabled"
  end

  def queued_post(**attrs)
    Fabricate(
      :reviewable_queued_post,
      created_by: Discourse.system_user,
      target_created_by: author,
      topic:,
      **attrs,
    )
  end

  def suggest(action_name, target: reviewable, confidence: 0.96, **attributes)
    AiReviewableSuggestion.where(reviewable_id: target.id).delete_all
    AiReviewableSuggestion.create!(
      reviewable: target,
      decision_model:,
      action_name:,
      confidence:,
      **attributes,
    )
  end

  describe "#index" do
    it "enforces access, lists pending items, omits handled items, and applies both thresholds to legacy scores" do
      low_confidence = suggest("post-agree_and_hide", confidence: 0.75)
      sign_in(flagger)
      get "/review/bulk.json"
      expect(response.status).to eq(403)

      SiteSetting.ai_reviewable_action_suggestions_enabled = false
      sign_in(moderator)
      get "/review/bulk.json"
      expect(response.status).to eq(403)
      SiteSetting.ai_reviewable_action_suggestions_enabled = true

      waiting = queued_post
      refused = queued_post
      suggest(nil, target: refused, confidence: nil)
      handled = queued_post(status: Reviewable.statuses[:approved])
      suggest("approve_post", target: handled)
      get "/review/bulk.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["total"]).to eq(3)
      expect(response.parsed_body["summary"]).to include("scanned" => 2, "total" => 3)
      expect(response.parsed_body["summary"]["counts"]).to include("uncertain" => 2, "waiting" => 1)
      expect(response.parsed_body["suggestions"]).to include(
        a_hash_including("id" => waiting.id, "assessment" => { "outcome" => "waiting" }),
      )
      expect(response.parsed_body["suggestions"].pluck("id")).not_to include(handled.id)
      expect(response.parsed_body["suggestions"].pluck("action")).to all(be_nil)

      get "/review.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["reviewables"].pluck("ai_suggested_action_name")).to all(be_nil)
      expect(response.parsed_body["reviewables"].pluck("ai_assessment")).to all(
        exclude("action_probabilities"),
      )

      SiteSetting.ai_reviewable_detection_min_confidence = 0.75

      get "/review/bulk.json", params: { outcome: "other" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["total"]).to eq(1)
      suggestion = response.parsed_body["suggestions"].sole
      expect(suggestion).to include(
        "id" => low_confidence.reviewable_id,
        "type" => "ReviewableFlaggedPost",
        "version" => reviewable.version,
        "title" => flagged_post.topic.title,
        "excerpt" => flagged_post.raw,
        "username" => flagged_post.user.username,
        "assessment" => a_hash_including("outcome" => "other", "confidence" => 0.75),
        "action" => {
          "server_action" => "agree_and_hide",
          "label" => I18n.t("reviewables.actions.agree_and_hide.title"),
          "destructive" => true,
        },
      )
      expect(suggestion).not_to have_key("blocked_reason")

      get "/review.json", params: { additional_filters: { ai_outcome: "other" }.to_json }
      expect(response.status).to eq(200)
      returned = response.parsed_body["reviewables"].sole
      expect(returned["id"]).to eq(reviewable.id)
      expect(returned["ai_suggested_action_name"]).to eq("post-agree_and_hide")
    end

    it "fills each page from the whole eligible queue, skipping higher-ranked blocked items" do
      sign_in(moderator)
      suggest("post-agree_and_edit")
      first = queued_post(score: 50)
      second = queued_post(score: 30)
      third = queued_post(score: 10)
      [first, second, third].each { |item| suggest("approve_post", target: item) }
      suggest("revise_and_reject_post", target: queued_post(score: 40))
      suggest("approve_post", target: queued_post(score: 60), confidence: 0.15)

      stub_const(described_class, :PER_PAGE, 2) do
        get "/review/bulk.json"
        expect(response.parsed_body).to include("total" => 6, "pages" => 3)
        expect(response.parsed_body["suggestions"].pluck("id")).not_to include(second.id)

        get "/review/bulk.json", params: { eligible_only: true }
        expect(response.parsed_body).to include("total" => 3, "pages" => 2)
        expect(response.parsed_body["suggestions"].pluck("id")).to eq([first.id, second.id])

        filters = { eligible_only: true, outcome: "other" }
        get "/review/bulk.json", params: filters.merge(page: 2)
        expect(response.parsed_body.dig("summary", "counts", "other")).to eq(5)
        expect(response.parsed_body["suggestions"].sole["id"]).to eq(third.id)

        get "/review/bulk.json",
            params: filters.merge(score_type: ReviewableScore.types[:inappropriate])
        expect(response.parsed_body).to include("total" => 0, "suggestions" => [])

        get "/review/bulk.json", params: filters.merge(modal_actions: ["approve_post"])
        expect(response.parsed_body).to include("total" => 0, "pages" => 1, "suggestions" => [])
      end
    end

    it "checks category topics once per batch when filtering eligible actions" do
      sign_in(admin)
      suggest("post-disagree")
      3.times do
        post = Fabricate(:post, user: author, topic: Fabricate(:topic, user: author))
        suggest(
          "post-disagree",
          target: PostActionCreator.create(flagger, post, :inappropriate).reviewable,
        )
      end

      stub_const(DiscourseAi::AiModeration::ReviewQueue, :ACTION_BATCH_SIZE, 2) do
        queries = track_sql_queries { get "/review/bulk.json", params: { eligible_only: true } }
        expect(response.parsed_body["total"]).to eq(4)
        expect(queries.grep(/FROM "categories" WHERE "categories"\."topic_id"/).size).to eq(2)
      end
    end

    it "excludes a legacy suggestion the system can perform but the admin cannot" do
      flagged_post.update!(hidden: true)
      suggest("post-ignore_and_do_nothing")
      sign_in(admin)

      expect(
        reviewable.reload.actions_for(Discourse.system_user.guardian).has?(:ignore_and_do_nothing),
      ).to be(true)
      get "/review/bulk.json", params: { outcome: "other" }
      expect(response.parsed_body["suggestions"].sole).to include(
        "blocked_reason" => "unavailable",
        "assessment" => a_hash_including("outcome" => "other", "detail" => "unavailable"),
      )

      get "/review/bulk.json", params: { outcome: "other", eligible_only: true }
      expect(response.parsed_body).to include("total" => 0, "suggestions" => [])
    end

    it "reports blocked reasons for unavailable, input-requiring, unclaimed, and claimed items" do
      suggest("post-agree_and_edit")
      queued_edit = queued_post
      suggest("revise_and_reject_post", target: queued_edit)
      queued_obsolete = queued_post
      suggest("obsolete", target: queued_obsolete)
      sign_in(moderator)

      get "/review/bulk.json"
      rows = response.parsed_body["suggestions"].index_by { |item| item["id"] }
      expect(rows.fetch(reviewable.id)["blocked_reason"]).to eq("needs_input")
      expect(rows.fetch(queued_edit.id)["blocked_reason"]).to eq("needs_input")
      expect(rows.fetch(queued_obsolete.id)).to include(
        "blocked_reason" => "unavailable",
        "action" => nil,
      )

      queued_edit.destroy!
      queued_obsolete.destroy!
      suggest("post-agree_and_hide")

      SiteSetting.reviewable_claiming = "required"
      get "/review/bulk.json"
      expect(response.parsed_body["suggestions"].sole["blocked_reason"]).to eq("must_claim")

      SiteSetting.reviewable_claiming = "optional"
      ReviewableClaimedTopic.create!(topic_id: reviewable.topic_id, user: admin)
      get "/review/bulk.json"
      expect(response.parsed_body["suggestions"].sole["blocked_reason"]).to eq("claimed_by_other")
      get "/review/bulk.json", params: { eligible_only: true }
      expect(response.parsed_body).to include("total" => 0, "suggestions" => [])
    end

    it "filters the whole visible queue before paging and never selects private content" do
      sign_in(admin)
      topic.update_columns(archetype: Archetype.private_message, category_id: nil)
      suggest("post-agree_and_hide")
      queued = {
        type: "ReviewableQueuedPost",
        created_by_id: moderator.id,
        force_review: true,
        score: 100,
      }
      Reviewable.insert_all!(Array.new(3) { queued.dup })

      stub_const(described_class, :PER_PAGE, 2) do
        get "/review/bulk.json", params: { outcome: "other" }
        expect(response.parsed_body["summary"]).to include("total" => 4, "scanned" => 1)
        expect(response.parsed_body["suggestions"].sole).to include(
          "id" => reviewable.id,
          "blocked_reason" => "private",
        )
        get "/review/bulk.json", params: { outcome: "waiting", page: 2 }
        expect(response.parsed_body["suggestions"].size).to eq(1)
      end
    end
  end

  describe "#scan" do
    it "counts and replaces only pending actions unavailable to the requesting admin" do
      Jobs.run_later!
      SiteSetting.ai_reviewable_action_decision_model = decision_model.id.to_s
      flagged_post.update!(hidden: true)
      hidden = suggest("post-ignore_and_do_nothing")
      obsolete = suggest("obsolete", target: queued_post)
      available = suggest("approve_post", target: queued_post)
      needs_input = suggest("revise_and_reject_post", target: queued_post)
      uncertain = suggest("obsolete", target: queued_post, confidence: 0.5)
      stale = suggest("obsolete", target: queued_post, reviewable_version: -1)
      resolved = suggest("obsolete", target: queued_post(status: Reviewable.statuses[:approved]))
      params = { operation: "rescan_unavailable" }
      sign_in(moderator)
      get "/review/bulk/summary.json", params: { include_unavailable: true }
      expect(response.parsed_body).not_to have_key("unavailable")
      post "/review/bulk/scan.json", params: params
      expect(response.status).to eq(403)

      sign_in(admin)
      get "/review/bulk/summary.json", params: { include_unavailable: true }
      expect(response.parsed_body["unavailable"]).to eq(2)
      post "/review/bulk/scan.json", params: params
      expect(response.status).to eq(204)
      backfill = Jobs::ReviewableSuggestionsBackfill
      args = backfill.jobs.last.fetch("args").sole.symbolize_keys
      get "/review/bulk/summary.json", params: { include_unavailable: true }
      expect(response.parsed_body).to include(
        "rescanning_unavailable" => true,
        "rescanned" => 0,
        "rescan_total" => 2,
      )
      late = suggest("obsolete", target: queued_post)
      stub_const(backfill, :BATCH_SIZE, 1) do
        DiscourseAi::Decisions.with_canned_answers(
          issue: false,
          other_concern: false,
          action: "post-disagree_and_restore",
        ) do |canned|
          backfill.new.execute(args)
          expect(canned.calls.size).to eq(1)
        end
        get "/review/bulk/summary.json", params: { include_unavailable: true }
        expect(response.parsed_body).to include("rescanned" => 1, "rescan_total" => 2)
        continuation = backfill.jobs.last.fetch("args").sole.symbolize_keys
        DiscourseAi::Decisions.with_canned_answers(
          issue: false,
          other_concern: false,
          action: "approve_post",
        ) do |canned|
          2.times { backfill.new.execute(continuation) }
          expect(canned.calls.size).to eq(1)
        end
      end

      expect(hidden.reviewable.reload.ai_reviewable_suggestion.action_name).to eq(
        "post-disagree_and_restore",
      )
      expect(obsolete.reviewable.reload.ai_reviewable_suggestion.action_name).to eq("approve_post")
      expect(reviewable.reload).to be_pending
      expect(flagged_post.reload).to be_hidden
      expect(AiReviewableSuggestion.all).to include(
        available,
        needs_input,
        uncertain,
        stale,
        resolved,
        late,
      )
      get "/review/bulk/summary.json", params: { include_unavailable: true }
      expect(response.parsed_body["unavailable"]).to eq(1)
    end

    it "only lets admins pause and request a new assessment of uncertain pending items" do
      Jobs.run_later!
      SiteSetting.ai_reviewable_action_decision_model = decision_model.id.to_s
      confident = suggest("post-agree_and_hide")
      unsure = suggest(nil, target: queued_post)
      waiting = queued_post
      sign_in(moderator)
      post "/review/bulk/scan.json", params: { operation: "rescan" }
      expect(response.status).to eq(403)
      expect(AiReviewableSuggestion.exists?(unsure.id)).to eq(true)

      sign_in(admin)
      post "/review/bulk/scan.json", params: { operation: "pause" }
      expect(response.status).to eq(204)
      get "/review/bulk/summary.json"
      expect(response.parsed_body["paused"]).to eq(true)

      post "/review/bulk/scan.json", params: { operation: "rescan" }
      expect(response.status).to eq(204)
      backfill = Jobs::ReviewableSuggestionsBackfill
      args = backfill.jobs.last.fetch("args").sole.symbolize_keys
      DiscourseAi::Decisions.with_canned_answers(
        issue: false,
        other_concern: false,
        action: "approve_post",
      ) do |canned|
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
