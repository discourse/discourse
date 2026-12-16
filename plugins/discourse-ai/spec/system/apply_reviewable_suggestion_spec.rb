# frozen_string_literal: true

RSpec.describe "Applying a suggested review action" do
  fab!(:moderator)
  fab!(:post)
  fab!(:reviewable) do
    PostActionCreator.create(
      Fabricate(:user, trust_level: TrustLevel[3]),
      post,
      :inappropriate,
    ).reviewable
  end
  fab!(:decision_model)
  let(:review_page) { PageObjects::Pages::Review.new }

  before do
    enable_current_plugin
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    SiteSetting.reviewable_claiming = "disabled"
    sign_in(moderator)
  end

  it "applies the suggested action from the queue" do
    AiReviewableSuggestion.create!(
      reviewable:,
      decision_model:,
      action_name: "post-agree_and_hide",
      confidence: 0.96,
    )
    visit("/review")
    action_label = I18n.t("reviewables.actions.agree_and_hide.title")
    button = find("button.ai-suggested-action", exact_text: action_label)
    expect(button["aria-label"]).to eq(
      I18n.t("js.discourse_ai.apply_review_suggestion", action: action_label),
    )
    button.click
    expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)
    expect(post.reload).to be_hidden
    expect(page).to have_no_css("button.ai-suggested-action")
  end

  it "completes a suggested staff edit and resolves the review" do
    AiReviewableSuggestion.create!(
      reviewable:,
      decision_model:,
      action_name: "post-agree_and_edit",
      confidence: 0.95,
    )
    review_page.visit_reviewable(reviewable)
    action_label = I18n.t("reviewables.actions.agree_and_edit.title")
    button = find("button.ai-suggested-action", exact_text: action_label)
    expect(button["aria-label"]).to eq(
      I18n.t("js.discourse_ai.apply_review_suggestion", action: action_label),
    )
    button.click
    composer = PageObjects::Components::Composer.new
    expect(composer).to have_value(post.raw)
    corrected = "The moderator corrected this post as part of the review."
    composer.fill_content(corrected)
    composer.submit
    expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)
    expect(post.reload.raw).to eq(corrected)
  end

  it "restores the ordinary approval button after editing a queued topic" do
    queued = Fabricate(:reviewable_queued_post_topic, force_review: true)
    AiReviewableSuggestion.create!(
      reviewable: queued,
      decision_model:,
      action_name: "approve_post",
      confidence: 0.99,
    )
    review_page.visit_reviewable(queued)
    expect(page).to have_css("button.ai-suggested-action")

    review_page.click_edit_post_button
    review_page.fill_post_content("This offer is completely different from the original post.")
    review_page.save_post_edit

    expect(page).to have_css(".reviewable-action.approve-post")
    expect(page).to have_no_css(".ai-suggested-action")
    expect(page).to have_css(".ai-review-assessment.--waiting")
    expect(queued.reload).to be_pending
  end

  it "falls back to the ordinary button when the suggestion was invalidated after loading" do
    queued = Fabricate(:reviewable_queued_post_topic, force_review: true)
    AiReviewableSuggestion.create!(
      reviewable: queued,
      decision_model:,
      action_name: "approve_post",
      confidence: 0.99,
    )
    review_page.visit_reviewable(queued)
    expect(page).to have_no_css(".reviewable-action.approve-post")

    DiscourseAi::AiModeration::ReviewQueue.invalidate(queued)
    find("button.ai-suggested-action").click
    expect(page).to have_css(".dialog-body", text: I18n.t("reviewables.conflict"))
    find(".dialog-footer .btn-primary").click

    expect(page).to have_no_css("button.ai-suggested-action")
    find(".reviewable-action.approve-post").click
    expect(review_page).to have_reviewable_with_no_problem_found_status(queued)
    expect(queued.reload).to be_approved
  end

  it "omits a stale action while keeping the available actions" do
    AiReviewableSuggestion.create!(
      reviewable:,
      decision_model:,
      action_name: "obsolete",
      confidence: 1.0,
    )
    review_page.visit_reviewable(reviewable)
    expect(review_page).to have_reviewable_action_dropdown
    expect(page).to have_no_css("button.ai-suggested-action")
  end
end
