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

  it "refreshes after a re-scan once the moderator closes the dialog, keeping only unchanged selections" do
    Jobs.run_later!
    admin = Fabricate(:admin)
    SiteSetting.ai_reviewable_action_decision_model = decision_model.id
    item = flag(hidden_post, "post-ignore_and_do_nothing")
    hidden_post.update!(hidden: true)
    unchanged = flag(kept_post, "post-disagree")
    changed = flag(skipped_post, "post-agree_and_hide")
    sign_in(admin)

    visit("/review/bulk")
    expect(page).to have_css(
      ".ai-review-rescan",
      text: I18n.t("js.discourse_ai.review_bulk.rescan.title", count: 1),
    )
    find(".ai-review-rescan__start").click
    expect(dialog).to have_content(I18n.t("js.discourse_ai.review_bulk.rescan.confirm", count: 1))
    dialog.click_no
    expect(page).to have_css(".ai-review-rescan__start")
    expect(Jobs::ReviewableSuggestionsBackfill.rescanning_unavailable?).to be(false)

    find(".ai-review-bulk__select-all").click
    expect(page).to have_css(".ai-review-bulk__checkbox:checked", count: 2)
    find(".ai-review-rescan__start").click
    dialog.click_yes
    expect(page).to have_css(
      ".ai-review-rescan",
      text: I18n.t("js.discourse_ai.review_bulk.rescan.running_progress", done: 0, total: 1),
    )
    find(".ai-review-bulk__apply").click
    expect(dialog).to be_open
    args = Jobs::ReviewableSuggestionsBackfill.jobs.last["args"].sole.symbolize_keys
    changed.ai_reviewable_suggestion.update!(action_name: "post-disagree")
    DiscourseAi::Decisions.with_canned_answers(
      issue: false,
      other_concern: false,
      action: "post-disagree_and_restore",
    ) { Jobs::ReviewableSuggestionsBackfill.new.execute(args) }
    expect(page).to have_no_css(".ai-review-rescan", wait: 10)
    expect(page).to have_css("#{row(item)} .ai-review-bulk__checkbox:disabled")
    dialog.click_no
    expect(page).to have_css("#{row(item)} .ai-review-bulk__checkbox:enabled:not(:checked)")
    expect(page).to have_css("#{row(unchanged)} .ai-review-bulk__checkbox:checked")
    expect(page).to have_css("#{row(changed)} .ai-review-bulk__checkbox:not(:checked)")
    expect(item.reload).to be_pending
  end

  it "only offers to re-scan suggestions outside the retry delay" do
    SiteSetting.ai_reviewable_action_decision_model = decision_model.id
    item = flag(hidden_post, "obsolete")
    key = Jobs::ReviewableSuggestionsBackfill::BACKOFF_KEY
    Discourse.redis.zadd(key, 10.minutes.from_now.to_i, item.id.to_s)
    sign_in(Fabricate(:admin))

    visit("/review/bulk")
    expect(page).to have_css(
      ".ai-review-rescan",
      text: I18n.t("js.discourse_ai.review_bulk.rescan.deferred", count: 1),
    )
    expect(page).to have_no_css(".ai-review-rescan__start")

    flag(kept_post, "obsolete")
    find(".ai-scan-summary__refresh").click
    find(".ai-review-rescan__start").click
    expect(dialog).to have_content(I18n.t("js.discourse_ai.review_bulk.rescan.confirm", count: 1))
    dialog.click_no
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

    eligible_only = PageObjects::Components::DToggleSwitch.new(".ai-review-bulk__eligible-only")
    expect(eligible_only).to be_unchecked
    expect(page).to have_css(
      ".ai-review-bulk__eligible-label",
      exact_text: I18n.t("js.discourse_ai.review_bulk.eligible_only"),
    )
    find(".ai-review-bulk__select-all").click
    find(".ai-review-bulk__eligible-label").click
    expect(page).to have_no_css(row(edited))
    expect(page).to have_css(".ai-review-bulk__row", count: 3)
    expect(page).to have_css(".ai-review-bulk__apply:disabled")

    find(".ai-review-bulk__select-all").click
    find(".ai-scan-summary__header .ai-scan-summary__refresh").click
    expect(page).to have_css(".ai-review-bulk__apply:disabled")
    expect(eligible_only).to be_checked
    expect(page).to have_no_css(row(edited))

    eligible_only.toggle
    expect(page).to have_css(row(edited))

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
