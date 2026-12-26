# frozen_string_literal: true

require "discourse_ip_info"

describe "Viewing reviewable item" do
  fab!(:admin)
  fab!(:group)
  fab!(:reviewable_flagged_post) do
    Fabricate(
      :reviewable_flagged_post,
      target_created_by: Fabricate(:user, email: "flagged@example.com"),
    )
  end

  let(:review_page) { PageObjects::Pages::Review.new }
  let(:review_note_form) { PageObjects::Components::ReviewNoteForm.new }

  before do
    group.add(admin)
    sign_in(admin)
  end

  describe "when the reviewable item is a flagged post" do
    it "shows the reviewable item with badges stating the flag reason and count" do
      _spam_reviewable_score =
        Fabricate(
          :reviewable_score,
          reviewable: reviewable_flagged_post,
          reviewable_score_type: ReviewableScore.types[:spam],
        )

      _off_topic_reviewable_score =
        Fabricate(
          :reviewable_score,
          reviewable: reviewable_flagged_post,
          reviewable_score_type: ReviewableScore.types[:off_topic],
        )

      _illegal_reviewable_score =
        Fabricate(
          :reviewable_score,
          reviewable: reviewable_flagged_post,
          reviewable_score_type: ReviewableScore.types[:illegal],
        )

      _inappropriate_reviewable_score =
        Fabricate(
          :reviewable_score,
          reviewable: reviewable_flagged_post,
          reviewable_score_type: ReviewableScore.types[:inappropriate],
        )

      _needs_approval_reviewable_score =
        Fabricate(
          :reviewable_score,
          reviewable: reviewable_flagged_post,
          reviewable_score_type: ReviewableScore.types[:needs_approval],
        )

      flag_reason_component =
        review_page.visit_reviewable(reviewable_flagged_post).flag_reason_component

      expect(flag_reason_component).to have_spam_flag_reason(reviewable_flagged_post, count: 1)
      expect(flag_reason_component).to have_off_topic_flag_reason(reviewable_flagged_post, count: 1)
      expect(flag_reason_component).to have_illegal_flag_reason(reviewable_flagged_post, count: 1)

      expect(flag_reason_component).to have_inappropriate_flag_reason(
        reviewable_flagged_post,
        count: 2,
      )

      expect(flag_reason_component).to have_needs_approval_flag_reason(
        reviewable_flagged_post,
        count: 1,
      )
    end

    it "shows the topic status, title link, category badge and tags of the topic associated with the reviewable item correctly" do
      post = reviewable_flagged_post.post
      topic = reviewable_flagged_post.topic
      category = Fabricate(:category)
      topic.change_category_to_id(category.id)
      tag_1 = Fabricate(:tag)
      tag_2 = Fabricate(:tag)
      topic.tags = [tag_1, tag_2]
      topic.closed = true
      topic.save!

      topic_link_component =
        review_page.visit_reviewable(reviewable_flagged_post).topic_link_component

      expect(topic_link_component).to have_closed_topic_status

      expect(topic_link_component).to have_topic_link(
        topic_title: topic.title,
        post_url: post.full_url,
      )

      expect(topic_link_component).to have_category_badge(category.name)
      expect(topic_link_component).to have_tag_link(tag_name: tag_1.name, tag_url: tag_1.url)
      expect(topic_link_component).to have_tag_link(tag_name: tag_2.name, tag_url: tag_2.url)

      # TODO: Add test for watched words highlighting
    end

    it "shows the flagged user email in Insights and keeps notes when switching tabs" do
      review_page.visit_reviewable(reviewable_flagged_post)
      expect(page).to have_selector(".review-container")

      review_page.click_timeline_tab
      review_note_form.add_note("This is a review note.")
      expect(review_page).to have_note("This is a review note.")
      expect(review_note_form.textarea_resize).to eq("vertical")

      review_page.click_insights_tab
      expect(page).to have_text("flagged@example.com")

      review_page.click_timeline_tab
      expect(review_page).to have_note("This is a review note.")
    end

    it "only shows a note on the reviewable it was added to" do
      other_reviewable = Fabricate(:reviewable_flagged_post)

      review_page.visit_reviewable(reviewable_flagged_post)
      review_note_form.add_note("This is a review note.")

      expect(page).to have_text("This is a review note.")

      review_page.visit_reviewable_from_user_menu(other_reviewable)

      expect(page).to have_no_text("This is a review note.")

      review_page.visit_reviewable_from_user_menu(reviewable_flagged_post)

      expect(page).to have_text("This is a review note.")
    end

    it "shows confirmation dialog when navigating away with unsaved note, but not after clearing the note" do
      dialog = PageObjects::Components::Dialog.new

      review_page.visit_reviewable(reviewable_flagged_post)
      review_page.click_timeline_tab

      review_note_form.form.fill_in("content", with: "This is a draft note")

      click_logo

      expect(dialog).to be_open
      expect(dialog).to have_content(I18n.t("js.form_kit.dirty_form"))

      dialog.click_no

      expect(page).to have_current_path("/review/#{reviewable_flagged_post.id}")

      review_note_form.form.fill_in("content", with: "")

      click_logo

      expect(dialog).to be_closed
      expect(page).to have_current_path("/")
    end

    describe "Moderation history" do
      fab!(:flagged_user) { reviewable_flagged_post.target_created_by }

      it "displays the number of times the user has been silenced, suspended and number of rejected posts" do
        UserHistory.create!(
          action: UserHistory.actions[:silence_user],
          target_user_id: flagged_user.id,
          acting_user_id: admin.id,
        )
        UserHistory.create!(
          action: UserHistory.actions[:silence_user],
          target_user_id: flagged_user.id,
          acting_user_id: admin.id,
        )
        UserHistory.create!(
          action: UserHistory.actions[:suspend_user],
          target_user_id: flagged_user.id,
          acting_user_id: admin.id,
        )
        ReviewableQueuedPost.create!(
          created_by: admin,
          target_created_by: flagged_user,
          status: Reviewable.statuses[:rejected],
          payload: {
            raw: "test post 1",
          },
        )
        ReviewableQueuedPost.create!(
          created_by: admin,
          target_created_by: flagged_user,
          status: Reviewable.statuses[:rejected],
          payload: {
            raw: "test post 2",
          },
        )

        review_page.visit_reviewable(reviewable_flagged_post)
        review_page.click_insights_tab

        expect(page).to have_text(
          I18n.t("js.review.insights.moderation_history.silenced", count: 2),
        )
        expect(page).to have_text(
          I18n.t("js.review.insights.moderation_history.suspended", count: 1),
        )
        expect(page).to have_text(
          I18n.t("js.review.insights.moderation_history.rejected_posts", count: 2),
        )
      end
    end

    describe "IP lookup" do
      fab!(:reviewable_flagged_post)

      before do
        reviewable_flagged_post.target_created_by.update!(ip_address: "81.2.69.142")

        DiscourseIpInfo.open_db(Rails.root.join("spec/fixtures/mmdb").to_s)
        Resolv::DNS
          .any_instance
          .stubs(:getname)
          .with("81.2.69.142")
          .returns("ip-81-2-69-142.example.com")
      end

      it "shows other accounts link when there are multiple accounts with same IP" do
        other_user_1 = Fabricate(:user, ip_address: "81.2.69.142")
        other_user_2 = Fabricate(:user, ip_address: "81.2.69.142")

        review_page.visit_reviewable(reviewable_flagged_post)
        review_page.click_insights_tab

        expect(review_page).to have_other_accounts_link(count: 2)
      end

      it "opens modal with account list when clicking other accounts link" do
        other_user = Fabricate(:user, username: "suspicious_user", ip_address: "81.2.69.142")

        review_page.visit_reviewable(reviewable_flagged_post)
        review_page.click_insights_tab
        review_page.click_other_accounts_link

        expect(review_page).to have_ip_lookup_modal
        expect(review_page).to have_account_in_modal(other_user.username)
      end

      it "shows IP location and hostname in Insights and updates the hostname on navigation" do
        other_reviewable =
          Fabricate(
            :reviewable_flagged_post,
            target_created_by: Fabricate(:user, ip_address: "2.125.160.216"),
          )

        Resolv::DNS
          .any_instance
          .stubs(:getname)
          .with("2.125.160.216")
          .returns("ip-2-125-160-216.example.com")

        review_page.visit_reviewable(reviewable_flagged_post)
        review_page.click_insights_tab

        expect(review_page).to have_ip_lookup_info
        expect(review_page).to have_ip_location("London, England, United Kingdom")
        expect(review_page).to have_ip_hostname("ip-81-2-69-142.example.com")

        review_page.visit_reviewable_from_user_menu(other_reviewable)
        review_page.click_insights_tab

        expect(review_page).to have_ip_hostname("ip-2-125-160-216.example.com")
      end

      context "when category moderator" do
        fab!(:category)
        fab!(:trust_level_1_user, :trust_level_1)
        fab!(:category_moderation_group) do
          Fabricate(
            :category_moderation_group,
            category: category,
            group: trust_level_1_user.groups.last,
          )
        end

        before do
          SiteSetting.enable_category_group_moderation = true
          reviewable_flagged_post.topic.change_category_to_id(category.id)
          sign_in trust_level_1_user
        end

        it "does not show IP information" do
          review_page.visit_reviewable(reviewable_flagged_post)
          review_page.click_insights_tab

          expect(review_page).to have_no_ip_lookup_info
        end
      end
    end
  end

  it "lets staff approve an already-published post" do
    SiteSetting.review_queue_consistent_answers = true
    reviewable = ReviewablePost.queue_for_review(Fabricate(:post))

    review_page.visit_reviewable(reviewable)

    expect(review_page).to have_context_question(
      reviewable,
      I18n.t("js.review.pending_post_approval"),
    )
    expect(review_page).to have_answers_starting_with(reviewable, ["Deny post", "Approve post"])

    review_page.select_action(reviewable, "post-approve")

    expect(review_page).to have_reviewable_with_no_problem_found_status(reviewable)
    expect(review_page).to have_no_problem_found_item_in_timeline(reviewable)
  end
end
