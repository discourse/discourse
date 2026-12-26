# frozen_string_literal: true

describe "Viewing reviewable item" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:group)
  fab!(:reviewable_flagged_post) do
    Fabricate(
      :reviewable_flagged_post,
      target_created_by: Fabricate(:user, email: "flagged@example.com"),
    )
  end

  let(:review_page) { PageObjects::Pages::Review.new }

  before do
    group.add(admin)
    sign_in(admin)
  end

  describe "when the reviewable item is a queued post" do
    fab!(:reviewable_queued_post)

    it "offers denial and approval for a queued post and lets staff edit its content" do
      review_page.visit_reviewable(reviewable_queued_post)

      expect(review_page).to have_context_question(
        reviewable_queued_post,
        I18n.t("js.review.pending_post_approval"),
      )
      expect(review_page).to have_answers_starting_with(
        reviewable_queued_post,
        ["Deny post", "Approve post"],
      )
      expect(review_page).to have_first_answer(reviewable_queued_post, "reviewable-action-dropdown")

      expect(page).to have_text("hello world post contents.")
      review_page.click_edit_post_button
      review_page.fill_post_content("Hello world from system spec!")
      review_page.save_post_edit

      expect(page).to have_text("Hello world from system spec!")
      expect(page).not_to have_text("hello world post contents.")
    end

    it "offers an explicit approve action instead of the question for a rejected queued post" do
      reviewable_queued_post.update!(status: Reviewable.statuses[:rejected])

      review_page.visit_reviewable(reviewable_queued_post)

      expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable_queued_post)
      expect(review_page).to have_context_question(
        reviewable_queued_post,
        I18n.t("js.review.moderator_actions"),
      )
      expect(page).to have_button(I18n.t("reviewables.actions.approve_post.action_title"))
    end
  end

  describe "when the reviewable item is a user" do
    fab!(:user)
    let(:rejection_reason_modal) { PageObjects::Modals::RejectReasonReviewable.new }
    let(:scrub_user_modal) { PageObjects::Modals::ScrubRejectedUser.new }

    before do
      SiteSetting.must_approve_users = true
      Jobs.run_immediately!
      user.update!(approved: false)
      user.activate
    end

    it "Allow to delete and scrub user" do
      reviewable = ReviewableUser.find_by_target_id(user.id)

      review_page.visit_reviewable(reviewable)

      expect(page).to have_text(user.name)
      expect(page).to have_link(user.username, href: "/admin/users/#{user.id}/#{user.username}")

      review_page.select_bundled_action(reviewable, "user-delete_user")
      rejection_reason_modal.fill_in_rejection_reason("Spamming the site")
      rejection_reason_modal.delete_user

      expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)

      expect(page).to have_text(user.name)

      expect(review_page).to have_no_context_question(
        reviewable,
        I18n.t("js.review.pending_account_approval"),
      )

      review_page.click_scrub_user_button

      expect(scrub_user_modal.scrub_button).to be_disabled

      scrubbing_reason = "a spammer who knows how to make GDPR requests"
      scrub_user_modal.fill_in_scrub_reason(scrubbing_reason)
      expect(scrub_user_modal.scrub_button).not_to be_disabled
      scrub_user_modal.scrub_button.click

      expect(review_page).to have_reviewable_with_scrubbed_by(reviewable, admin.username)
      expect(review_page).to have_reviewable_with_scrubbed_reason(reviewable, scrubbing_reason)
      expect(review_page).to have_reviewable_with_scrubbed_at(
        reviewable,
        reviewable.payload["scrubbed_at"],
      )
      expect(page).not_to have_text(user.name)
    end

    it "Allows to delete and block user" do
      reviewable = ReviewableUser.find_by_target_id(user.id)

      review_page.visit_reviewable(reviewable)
      review_page.select_bundled_action(reviewable, "user-delete_user_block")
      rejection_reason_modal.fill_in_rejection_reason("Spamming the site")
      rejection_reason_modal.delete_user
      expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)
      expect(review_page).to have_problem_confirmed_item_in_timeline(reviewable)
    end

    it "Allows to approve user" do
      reviewable = ReviewableUser.find_by_target_id(user.id)

      review_page.visit_reviewable(reviewable)

      expect(review_page).to have_context_question(
        reviewable,
        I18n.t("js.review.pending_account_approval"),
      )
      expect(review_page).to have_answers_starting_with(
        reviewable,
        ["Deny account", "Approve account"],
      )

      review_page.click_approve_user_button

      expect(review_page).to have_reviewable_with_no_problem_found_status(reviewable)
      expect(review_page).to have_no_problem_found_item_in_timeline(reviewable)
    end
  end

  it "lets a moderator approve a flagged account that already has access" do
    SiteSetting.review_queue_consistent_answers = true
    member = Fabricate(:user, approved: true)
    reviewable = Fabricate(:reviewable_user, target: member)
    reviewable.add_score(
      Discourse.system_user,
      ReviewableScore.types[:needs_approval],
      reason: "account_flag",
    )

    review_page.visit_reviewable(reviewable)

    expect(review_page).to have_context_question(reviewable, I18n.t("js.review.account_review"))
    expect(review_page).to have_answers_starting_with(
      reviewable,
      ["Deny account", "Approve account"],
    )

    review_page.select_action(reviewable, "user-approve_account_review")
    expect(review_page).to have_reviewable_with_no_problem_found_status(reviewable)
    expect(review_page).to have_no_problem_found_item_in_timeline(reviewable)
  end

  describe "without consistent review answers" do
    fab!(:user)

    before do
      SiteSetting.review_queue_consistent_answers = false
      SiteSetting.must_approve_users = true
      Jobs.run_immediately!
      user.update!(approved: false)
      user.activate
    end

    it "asks for approval of a queued post, with approval first" do
      reviewable = Fabricate(:reviewable_queued_post)

      review_page.visit_reviewable(reviewable)

      expect(review_page).to have_context_question(
        reviewable,
        I18n.t("js.review.context_question.approve_post"),
      )
      expect(review_page).to have_answers_starting_with(reviewable, %w[Yes No])
      expect(review_page).to have_first_answer(reviewable, "approve-post")
    end

    it "labels an approved user as approved" do
      reviewable = ReviewableUser.find_by_target_id(user.id)

      review_page.visit_reviewable(reviewable)

      expect(review_page).to have_context_question(
        reviewable,
        I18n.t("js.review.context_question.approve_user"),
      )

      review_page.click_approve_user_button

      expect(review_page).to have_reviewable_with_approved_status(reviewable)
      expect(review_page).to have_approved_item_in_timeline(reviewable)
    end
  end

  describe "moderator" do
    before do
      group.add(admin)
      group.add(moderator)
      sign_in(moderator)
    end

    it "shows claimed and unclaimed events in the timeline" do
      SiteSetting.reviewable_claiming = "required"

      review_page.visit_reviewable(reviewable_flagged_post)
      expect(review_page).to have_history_items(count: 2)
      expect(review_page).to have_created_at_history_item

      review_page.click_claim_reviewable
      page.refresh
      expect(review_page).to have_history_items(count: 3)
      expect(review_page).to have_claimed_history_item(moderator)

      review_page.click_unclaim_reviewable
      page.refresh
      expect(review_page).to have_history_items(count: 4)
      expect(review_page).to have_unclaimed_history_item(moderator)

      # remove history items created by deleted users
      UserDestroyer.new(admin).destroy(moderator)
      sign_in(admin)
      review_page.visit_reviewable(reviewable_flagged_post)

      expect(review_page).to have_history_items(count: 2)
    end
  end
end
