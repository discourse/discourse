# frozen_string_literal: true

RSpec.describe "Bulk applying suggested review actions" do
  fab!(:category_moderator, :trust_level_3)
  fab!(:group)
  fab!(:decision_model)
  fab!(:flagger, :trust_level_3)
  fab!(:author, :user)
  fab!(:other_author, :user)
  fab!(:topic) { Fabricate(:topic, user: author) }
  fab!(:hidden_post) { Fabricate(:post, topic:, user: author) }
  fab!(:kept_post) { Fabricate(:post, topic:, user: other_author) }
  fab!(:skipped_post) { Fabricate(:post, topic:, user: author) }
  fab!(:edited_post) { Fabricate(:post, topic:, user: author) }

  let(:dialog) { PageObjects::Components::Dialog.new }

  before do
    enable_current_plugin
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    SiteSetting.reviewable_claiming = "disabled"
  end

  def flag(post, action_name)
    reviewable = PostActionCreator.create(flagger, post, :inappropriate).reviewable
    AiReviewableSuggestion.create!(reviewable:, decision_model:, action_name:, confidence: 0.96)
    reviewable
  end

  def row(reviewable)
    ".ai-review-bulk__row[data-reviewable-id='#{reviewable.id}']"
  end

  it "lets a category moderator apply selected suggestions and leaves the rest pending" do
    SiteSetting.enable_category_group_moderation = true
    group.add(category_moderator)
    CategoryModerationGroup.create!(category: topic.category, group:)
    sign_in(category_moderator)

    hidden = flag(hidden_post, "post-agree_and_hide")
    kept = flag(kept_post, "post-disagree")
    skipped = flag(skipped_post, "post-agree_and_hide")
    edited = flag(edited_post, "post-agree_and_edit")

    visit("/review")
    expect(page).to have_css(".ai-scan-summary")
    expect(page).to have_css(".ai-suggested-action")
    expect(page).to have_no_link(href: "/review/settings")
    expect(page).to have_no_css(".ai-scan-summary__instructions, .ai-scan-summary__scan-btn")
    find(".ai-review-bulk-nav-item a").click

    expect(page).to have_css(".ai-review-bulk__apply:disabled")
    expect(page).to have_css("#{row(edited)} .ai-review-bulk__checkbox:disabled")
    within(row(edited)) do
      expect(page).to have_link(
        I18n.t("reviewables.actions.agree_and_edit.title"),
        href: "/review/#{edited.id}",
      )
    end

    find("#{row(hidden)} .ai-review-bulk__checkbox").click
    find("#{row(kept)} .ai-review-bulk__checkbox").click
    find(".ai-review-bulk__apply").click
    dialog.click_danger

    applied = I18n.t("js.discourse_ai.review_bulk.status.applied")
    expect(page).to have_css("#{row(hidden)} .ai-review-bulk__status", text: applied)
    expect(page).to have_css("#{row(kept)} .ai-review-bulk__status", text: applied)
    expect(page).to have_no_css("#{row(skipped)} .ai-review-bulk__status", text: applied)

    expect(hidden_post.reload).to be_hidden
    expect(hidden.reload).to be_approved
    expect(kept.reload).to be_rejected
    expect(skipped.reload).to be_pending
    expect(edited.reload).to be_pending
  end
end
