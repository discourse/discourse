# frozen_string_literal: true

RSpec.describe "Applying a suggested review action" do
  fab!(:moderator)
  fab!(:flagger, :trust_level_3)
  fab!(:author, :user)
  fab!(:topic) { Fabricate(:topic, user: author) }
  fab!(:hide_post) { Fabricate(:post, topic:, user: author) }
  fab!(:edit_post) { Fabricate(:post, topic:, user: author) }
  fab!(:decision_model)

  let(:review_page) { PageObjects::Pages::Review.new }

  before do
    enable_current_plugin
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    SiteSetting.reviewable_claiming = "disabled"
    sign_in(moderator)
  end

  def suggest(reviewable, action_name, confidence: 0.96)
    AiReviewableSuggestion.create!(reviewable:, decision_model:, action_name:, confidence:)
  end

  def flag(post, action_name)
    reviewable = PostActionCreator.create(flagger, post, :inappropriate).reviewable
    suggest(reviewable, action_name)
    reviewable
  end

  def queue_topic
    queued =
      Fabricate(
        :reviewable_queued_post_topic,
        force_review: true,
        created_by: Discourse.system_user,
        target_created_by: author,
        category: topic.category,
      )
    suggest(queued, "approve_post", confidence: 0.99)
    queued
  end

  def card(reviewable)
    ".review-item[data-reviewable-id='#{reviewable.id}']"
  end

  it "places the assessment after the timeline on mobile", mobile: true do
    item = queue_topic
    visit("/review")

    within(card(item)) do
      expect(page).to have_css(".review-item__insights ~ .ai-review-assessment")
      expect(page).to have_css(".ai-review-assessment", count: 1)
      expect(page).to have_css(".review-item__aside .ai-suggested-action")
    end
  end

  it "applies suggested actions and staff edits and falls back on edit or invalidation" do
    hide_item = flag(hide_post, "post-agree_and_hide")
    edit_item = flag(edit_post, "post-agree_and_edit")
    queued_edit = queue_topic
    queued_conflict = queue_topic

    visit("/review")

    hide_label = I18n.t("reviewables.actions.agree_and_hide.title")
    within(card(hide_item)) do
      expect(page).to have_css(".review-item__flag-summary .ai-review-assessment")
      expect(page).to have_no_css(".review-item__aside .ai-review-assessment")
      button = find("button.ai-suggested-action", exact_text: hide_label)
      expect(button["aria-label"]).to eq(
        I18n.t("js.discourse_ai.apply_review_suggestion", action: hide_label),
      )
      button.click
      expect(page).to have_no_css("button.ai-suggested-action")
    end
    expect(review_page).to have_reviewable_with_problem_confirmed_status(hide_item)
    expect(hide_post.reload).to be_hidden

    edit_label = I18n.t("reviewables.actions.agree_and_edit.title")
    within(card(edit_item)) do
      button = find("button.ai-suggested-action", exact_text: edit_label)
      expect(button["aria-label"]).to eq(
        I18n.t("js.discourse_ai.apply_review_suggestion", action: edit_label),
      )
      button.click
    end
    composer = PageObjects::Components::Composer.new
    expect(composer).to have_value(edit_post.raw)
    corrected = "The moderator corrected this post as part of the review."
    composer.fill_content(corrected)
    composer.submit
    expect(review_page).to have_reviewable_with_problem_confirmed_status(edit_item)
    expect(edit_post.reload.raw).to eq(corrected)

    within(card(queued_edit)) do
      expect(page).to have_css("button.ai-suggested-action")
      find(".reviewable-action.edit").click
      find(".d-editor-input").fill_in(
        with: "This offer is completely different from the original post.",
      )
      find(".reviewable-action.save-edit").click
      expect(page).to have_css(".reviewable-action.approve-post")
      expect(page).to have_no_css(".ai-suggested-action")
      expect(page).to have_css(".ai-review-assessment.--waiting")
    end
    expect(queued_edit.reload).to be_pending

    within(card(queued_conflict)) do
      expect(page).to have_no_css(".reviewable-action.approve-post")
      DiscourseAi::AiModeration::ReviewQueue.invalidate(queued_conflict)
      find("button.ai-suggested-action").click
    end
    expect(page).to have_css(".dialog-body", text: I18n.t("reviewables.conflict"))
    find(".dialog-footer .btn-primary").click

    within(card(queued_conflict)) do
      expect(page).to have_no_css("button.ai-suggested-action")
      expect(page).to have_css(".reviewable-action.approve-post")
    end
  end
end
