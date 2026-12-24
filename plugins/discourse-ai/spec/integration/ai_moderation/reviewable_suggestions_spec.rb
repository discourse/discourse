# frozen_string_literal: true

RSpec.describe "AI reviewable suggestions" do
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

  def queued_topic(**attrs)
    Fabricate(
      :reviewable_queued_post_topic,
      created_by: Discourse.system_user,
      target_created_by: author,
      category: topic.category,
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

  context "with a category moderator" do
    fab!(:group)
    fab!(:other_category, :category)
    fab!(:group_user) { Fabricate(:group_user, group:, user: other_user) }
    fab!(:category_moderation_group) do
      CategoryModerationGroup.create!(category: reviewable.category, group:)
    end

    before do
      SiteSetting.enable_category_group_moderation = true
      sign_in(other_user)
    end

    it "scopes queue, action scores, actions, and admin-only controls to the moderator's category" do
      outside = queued_topic(category: other_category, force_review: true)
      outside_suggestion = suggest("approve_post", target: outside)

      suggestion =
        suggest(
          "post-agree_and_hide",
          evaluation_mode: "inappropriate",
          issue_probability: 0.98,
          confidence: 0.6,
          action_probabilities: {
            "post-agree_and_hide" => 0.6,
            "post-agree_and_suspend" => 0.4,
          },
        )
      get "/review/#{reviewable.id}.json"
      assessment = response.parsed_body.dig("reviewable", "ai_assessment")
      expect(assessment).to include(
        "action_probabilities" => {
          "post-agree_and_hide" => 0.6,
        },
        "ranked_action_label" => I18n.t("reviewables.actions.agree_and_hide.title"),
      )
      expect(assessment).not_to include("action_name", "suggestion_id")

      suggestion.update!(
        action_name: "post-agree_and_suspend",
        action_probabilities: {
          "post-agree_and_suspend" => 0.6,
          "post-agree_and_hide" => 0.4,
        },
      )
      SiteSetting.ai_reviewable_action_min_confidence = 0.6
      get "/review.json"
      item = response.parsed_body["reviewables"].sole
      expect(item).not_to have_key("ai_suggested_action_name")
      expect(item["ai_assessment"]).not_to include(
        "action_name",
        "suggestion_id",
        "action_probabilities",
        "ranked_action_label",
        "action_confidence",
      )

      get "/review/bulk.json"
      expect(response.parsed_body.fetch("summary")).to include("total" => 1, "scanned" => 1)
      expect(response.parsed_body.fetch("summary")).not_to include("blocker", "paused")
      expect(response.parsed_body["suggestions"].sole).to include(
        "blocked_reason" => "unavailable",
        "action" => nil,
        "suggestion_id" => nil,
      )
      expect(response.parsed_body["suggestions"].sole["assessment"]).not_to include(
        "action_probabilities",
        "action_confidence",
      )

      put "/review/#{reviewable.id}/perform/agree_and_suspend.json",
          params: {
            version: reviewable.version,
            ai_suggestion_id: suggestion.id,
          }
      expect(response.status).to eq(403)
      expect(reviewable.reload).to be_pending

      suggestion = suggest("post-disagree")
      get "/review.json", params: { additional_filters: { ai_outcome: "waiting" }.to_json }
      expect(response.parsed_body["reviewables"]).to be_empty

      put "/review/#{outside.id}/perform/approve_post.json",
          params: {
            version: outside.version,
            ai_suggestion_id: outside_suggestion.id,
          }
      expect(response.status).to eq(404)
      expect(outside.reload).to be_pending

      put "/review/#{reviewable.id}/perform/disagree.json",
          params: {
            version: reviewable.version,
            ai_inline_suggestion_id: suggestion.id,
          }
      expect(response.status).to eq(200)
      expect(reviewable.reload).to be_rejected

      post "/review/bulk/scan.json", params: { operation: "pause" }
      expect(response.status).to eq(403)

      group.remove(other_user)
      get "/review/bulk.json"
      expect(response.status).to eq(403)
    end
  end

  describe "applying a suggestion" do
    before { sign_in(moderator) }

    it "rejects threshold-failing, obsolete, and post-edit suggestions before applying fresh ones" do
      weak =
        suggest(
          "post-agree_and_hide",
          evaluation_mode: "inappropriate",
          issue_probability: 0.89,
          action_probabilities: {
            "post-agree_and_hide" => 0.96,
          },
        )
      SiteSetting.ai_reviewable_detection_min_confidence = 0.9
      get "/review.json"
      assessment = response.parsed_body["reviewables"].sole["ai_assessment"]
      expect(assessment).to include("verdict" => "inappropriate", "detail" => "weak_verdict")
      expect(assessment).not_to have_key("action_probabilities")

      put "/review/#{reviewable.id}/perform/agree_and_hide.json",
          params: {
            version: reviewable.version,
            ai_suggestion_id: weak.id,
          }
      expect(response.status).to eq(409)
      expect(flagged_post.reload).not_to be_hidden

      SiteSetting.ai_reviewable_detection_min_confidence = 0.85
      previous = suggest("post-disagree")
      SiteSetting.ai_reviewable_action_suggestions_enabled = false
      PostActionCreator.create(other_user, flagged_post, :spam)
      SiteSetting.ai_reviewable_action_suggestions_enabled = true
      expect(reviewable.reload.ai_reviewable_suggestion).to be_nil

      current = suggest("post-disagree")
      put "/review/#{reviewable.id}/perform/disagree.json",
          params: {
            version: reviewable.version,
            ai_suggestion_id: previous.id,
          }
      expect(response.status).to eq(409)

      SiteSetting.discourse_ai_enabled = false
      flagged_post.revise(moderator, raw: "The original reported text has been replaced.")
      SiteSetting.discourse_ai_enabled = true

      put "/review/#{reviewable.id}/perform/disagree.json",
          params: {
            version: reviewable.version,
            ai_inline_suggestion_id: current.id,
          }
      expect(response.status).to eq(409)
      expect(reviewable.reload.ai_reviewable_suggestion).to be_nil

      fresh = suggest("post-disagree")
      put "/review/#{reviewable.id}/perform/disagree.json",
          params: {
            version: reviewable.version,
            ai_suggestion_id: fresh.id,
          }
      expect(response.status).to eq(200)
      expect(reviewable.reload).to be_rejected
    end

    it "keeps moderator silences and only lifts an associated automatic silence when confirmed" do
      item = queued_topic(force_review: true)
      suggestion = suggest("approve_post", target: item)

      UserSilencer.silence(author, moderator, reason: "Unrelated conduct", keep_posts: true)
      path = "/review/#{item.id}/perform/approve_post.json"
      params = { version: item.version, ai_suggestion_id: suggestion.id }

      put path, params: params
      expect(response.status).to eq(409)
      expect(author.reload).to be_silenced
      expect(item.reload).to be_pending

      UserSilencer.unsilence(author)
      UserSilencer.silence(
        author,
        Discourse.system_user,
        reviewable_id: item.id,
        reason: "Automatic hold",
      )

      put path, params: params
      expect(response.status).to eq(409)
      expect(author.reload).to be_silenced

      put path, params: params.merge(ai_lifts_silence: true)
      expect(response.status).to eq(200)
      expect(author.reload).not_to be_silenced
    end
  end
end
