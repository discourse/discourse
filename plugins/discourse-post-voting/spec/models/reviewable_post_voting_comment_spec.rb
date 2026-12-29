# frozen_string_literal: true

RSpec.describe ReviewablePostVotingComment, type: :model do
  fab!(:comment_poster, :user)
  fab!(:flagger) { Fabricate(:user, group_ids: [Group::AUTO_GROUPS[:trust_level_1]]) }
  fab!(:topic) { Fabricate(:topic, subtype: Topic::POST_VOTING_SUBTYPE) }
  fab!(:post) { Fabricate(:post, topic: topic) }
  fab!(:comment) { Fabricate(:post_voting_comment, user: comment_poster, post: post) }
  let(:guardian) { Guardian.new(flagger) }
  fab!(:admin)
  let(:admin_guardian) { Guardian.new(admin) }

  fab!(:moderator)
  fab!(:user)

  fab!(:reviewable) do
    Fabricate(:reviewable_post_voting_comment, target: comment, created_by: moderator)
  end

  describe "#post" do
    it "returns the post that the comment belongs to" do
      expect(reviewable.post).to eq(post)
    end
  end

  describe "when the commented post is moved to another topic" do
    fab!(:source_category, :category)
    fab!(:source_topic) do
      Fabricate(:topic, category: source_category, subtype: Topic::POST_VOTING_SUBTYPE)
    end
    fab!(:destination_category, :category)
    fab!(:destination_topic) { Fabricate(:topic, category: destination_category) }
    fab!(:original_post) { Fabricate(:post, topic: source_topic) }
    fab!(:answer) { Fabricate(:post, topic: source_topic) }
    fab!(:answer_comment) { Fabricate(:post_voting_comment, post: answer) }

    fab!(:moved_reviewable) do
      PostVoting::CommentReviewQueue.new.flag_comment(
        answer_comment,
        flagger.guardian,
        ReviewableScore.types[:spam],
      )[
        :reviewable
      ]
    end

    it "updates the reviewable's topic and category to the post's new location" do
      expect(moved_reviewable).to have_attributes(
        topic_id: source_topic.id,
        category_id: source_category.id,
      )

      PostMover.new(source_topic, admin, [answer.id]).to_topic(destination_topic.id)

      expect(moved_reviewable.reload).to have_attributes(
        topic_id: destination_topic.id,
        category_id: destination_category.id,
      )
    end
  end

  describe "#build_actions" do
    it "requests classification only for account penalties when the comment is deleted" do
      comment.trash!
      actions = reviewable.actions_for(moderator.guardian).to_a

      expect(actions.select(&:dsa_classification_required).map(&:server_action)).to contain_exactly(
        "agree_and_silence",
        "agree_and_suspend",
      )
    end

    it "requests classification for actions that restrict content or the author" do
      actions = reviewable.actions_for(moderator.guardian).to_a

      expect(actions.select(&:dsa_classification_required).map(&:server_action)).to contain_exactly(
        "agree_and_silence",
        "agree_and_suspend",
        "agree_and_delete",
        "delete_and_agree",
      )
    end
  end

  describe "#perform" do
    it "keeps the comment deleted without sending a removal notice" do
      Jobs.run_immediately!
      comment.trash!(comment_poster)

      expect {
        expect(reviewable.perform(moderator, :agree_and_keep_deleted)).to be_success
      }.not_to change { Topic.where(archetype: Archetype.private_message).count }
    end

    it "notifies the comment author after the parent answer is removed" do
      Jobs.run_immediately!

      answer = Fabricate(:post, topic:)
      comment.update!(post: answer)
      PostDestroyer.new(moderator, answer).destroy

      expect(reviewable.reload.perform(moderator, :agree_and_delete)).to be_success

      notice = Topic.find_by!(title: "Flagged comment removed by staff")
      expect(notice.allowed_users).to include(comment_poster)
      cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
      link = cooked.css("a").find { |anchor| anchor.text == "your comment" }
      expect(link&.[]("href")).to end_with(topic.relative_url)
    end

    it "sends the removal and appeal notice without a link to a restricted topic" do
      Jobs.run_immediately!
      enable_dsa_reporting
      SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

      expect(reviewable.reload.perform(admin, :agree_and_delete)).to be_success

      notice = Topic.find_by!(title: "Flagged comment removed by staff")
      expect(notice.allowed_users).to include(comment_poster)
      cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
      expect(cooked.text).to include("your comment was removed")
      expect(cooked.css("a").map(&:text)).not_to include("your comment")
      expect(cooked.at_css('a[href="mailto:appeals@example.com"]')).to be_present
    end

    it "sends the removal and appeal notice without a link to a deleted topic" do
      Jobs.run_immediately!
      enable_dsa_reporting
      SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      PostDestroyer.new(moderator, post).destroy

      expect(reviewable.reload.perform(moderator, :agree_and_delete)).to be_success

      notice = Topic.find_by!(title: "Flagged comment removed by staff")
      expect(notice.allowed_users).to include(comment_poster)
      cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
      expect(cooked.text).to include("your comment was removed")
      expect(cooked.css("a").map(&:text)).not_to include("your comment")
      expect(cooked.at_css('a[href="mailto:appeals@example.com"]')).to be_present
    end

    it "suspends the author and deletes the flagged comment" do
      reviewable.update!(target_created_by: comment_poster)

      result =
        reviewable.perform(
          moderator,
          :agree_and_suspend,
          reason: "spam",
          suspend_until: 2.days.from_now,
        )

      expect(result).to be_success
      expect(comment_poster.reload).to be_suspended
      expect(comment.reload.deleted_at).to be_present
      expect(reviewable.reload).to be_approved
    end

    it "keeps the content and reviewable unchanged when silence details are invalid" do
      reviewable.update!(target_created_by: comment_poster)

      result = reviewable.perform(moderator, :agree_and_silence, reason: "spam")

      expect(result).not_to be_success
      expect(comment_poster.reload).not_to be_silenced
      expect(comment.reload.deleted_at).to be_nil
      expect(reviewable.reload).to be_pending
    end

    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        reviewable.update!(target_created_by: comment.user)
        freeze_time
        enable_dsa_reporting
      end

      it "creates no statement when agree_and_keep_comment handles the post voting comment reviewable" do
        expect {
          expect(reviewable.perform(moderator, :agree_and_keep_comment)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "records a statement when agree_and_delete handles the post voting comment reviewable" do
        expect { reviewable.perform(moderator, :agree_and_delete) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged voting comment was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => comment.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "records a statement when delete_and_agree handles the post voting comment reviewable" do
        expect { reviewable.perform(moderator, :delete_and_agree) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged voting comment was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => comment.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "keeps deleted content deleted without DSA classification" do
        comment.trash!(moderator)

        actions = reviewable.actions_for(moderator.guardian).to_a
        keep_deleted = actions.find { |action| action.server_action == "agree_and_keep_deleted" }
        expect(keep_deleted.dsa_classification_required).to eq(false)

        expect {
          expect(reviewable.perform(moderator, :agree_and_keep_deleted)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when agree_and_restore handles the post voting comment reviewable" do
        comment.trash!(moderator)

        expect {
          expect(reviewable.perform(moderator, :agree_and_restore)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when disagree_and_restore handles the post voting comment reviewable" do
        comment.trash!(moderator)

        expect {
          expect(reviewable.perform(moderator, :disagree_and_restore)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when disagree handles the post voting comment reviewable" do
        expect { expect(reviewable.perform(moderator, :disagree)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when ignore handles the post voting comment reviewable" do
        expect { expect(reviewable.perform(moderator, :ignore)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a statement when agree_and_suspend handles the post voting comment reviewable" do
        expect {
          reviewable.perform(
            moderator,
            :agree_and_suspend,
            reason: "Spam",
            suspend_until: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged voting comment was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => comment.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
          "end_date_account_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when agree_and_silence handles the post voting comment reviewable" do
        expect {
          reviewable.perform(
            moderator,
            :agree_and_silence,
            reason: "Spam",
            silenced_till: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" =>
            "The author of the flagged voting comment had their ability to participate restricted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => comment.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_provision" => "DECISION_PROVISION_PARTIAL_SUSPENSION",
          "end_date_service_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end
    end
  end

  it "agree_and_keep agrees with the flag and doesn't delete the comment" do
    reviewable.perform(moderator, :agree_and_keep_comment)

    expect(reviewable).to be_approved
    expect(comment.reload.deleted_at).not_to be_present
  end

  it "agree_and_delete agrees with the flag and deletes the comment" do
    comment_id = comment.id
    reviewable.perform(moderator, :agree_and_delete)

    expect(reviewable).to be_approved
    expect(PostVotingComment.with_deleted.find_by(id: comment_id).deleted_at).to be_present
  end

  it "agree_and_restore agrees with the flag and restores the comment" do
    comment.trash!(user)
    reviewable.perform(moderator, :agree_and_restore)

    expect(reviewable).to be_approved
    expect(comment.reload.deleted_at).to be_nil
  end

  it "perform_disagree disagrees with the flag and does nothing" do
    reviewable.perform(moderator, :disagree)

    expect(reviewable).to be_rejected
  end

  it "perform_disagree_and_restore disagrees with the flag and restores the comment" do
    comment.trash!(user)
    reviewable.perform(moderator, :disagree_and_restore)

    expect(reviewable).to be_rejected
    expect(comment.reload.deleted_at).to be_nil
  end

  it "perform_ignore ignores the flag and does nothing" do
    reviewable.perform(moderator, :ignore)

    expect(reviewable).to be_ignored
    expect(comment.reload.deleted_at).not_to be_present
  end

  context "when the flagged comment author is silenced" do
    context "when the user was silenced for this post" do
      before do
        UserSilencer.silence(
          comment_poster,
          Discourse.system_user,
          silenced_till: 10.minutes.from_now,
          reason: I18n.t("post_voting.comment.errors.auto_silence_from_flags"),
          post_id: post.id,
        )
      end

      it "perform_disagree unsilences the user" do
        reviewable.perform(moderator, :disagree)

        expect(comment_poster.reload.silenced?).to eq(false)
      end

      it "perform_disagree_and_restore unsilences the user" do
        comment.trash!(user)
        reviewable.perform(moderator, :disagree_and_restore)

        expect(comment_poster.reload.silenced?).to eq(false)
      end

      it "attributes the unsilence to the reviewable" do
        reviewable.perform(moderator, :disagree)

        history =
          UserHistory.find_by(
            action: UserHistory.actions[:unsilence_user],
            target_user_id: comment_poster.id,
          )

        expect(history.acting_user_id).to eq(moderator.id)
        expect(history.reviewable_id).to eq(reviewable.id)
      end
    end

    context "when the user was silenced for a different reason" do
      before do
        UserSilencer.silence(
          comment_poster,
          Discourse.system_user,
          silenced_till: 10.minutes.from_now,
          reason: "unrelated reason",
        )
      end

      it "perform_disagree does not unsilence the user" do
        reviewable.perform(moderator, :disagree)

        expect(comment_poster.reload.silenced?).to eq(true)
      end

      it "perform_disagree_and_restore does not unsilence the user" do
        comment.trash!(user)
        reviewable.perform(moderator, :disagree_and_restore)

        expect(comment_poster.reload.silenced?).to eq(true)
        expect(comment.reload.deleted_at).to be_nil
      end
    end
  end

  context "when author of the flagged comment is deleted" do
    it "deletes comment and review" do
      UserDestroyer.new(Discourse.system_user).destroy(comment_poster, { delete_posts: true })
      expect { comment_poster.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { comment.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { reviewable.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  context "with category group moderators" do
    fab!(:group)
    fab!(:category_mod) { Fabricate(:user, groups: [group]) }

    before do
      SiteSetting.enable_category_group_moderation = true
      Fabricate(:category_moderation_group, category: topic.category, group: group)
    end

    context "when the user was silenced for this post" do
      before do
        UserSilencer.silence(
          comment_poster,
          Discourse.system_user,
          silenced_till: 10.minutes.from_now,
          reason: I18n.t("post_voting.comment.errors.auto_silence_from_flags"),
          post_id: post.id,
        )
      end

      it "allows category moderator to unsilence the user by disagreeing" do
        reviewable.perform(category_mod, :disagree)

        expect(reviewable).to be_rejected
        expect(comment_poster.reload.silenced?).to eq(false)
      end
    end

    context "when the user was silenced for a different post" do
      fab!(:other_post, :post)

      before do
        UserSilencer.silence(
          comment_poster,
          Discourse.system_user,
          silenced_till: 10.minutes.from_now,
          reason: "silenced for different post",
          post_id: other_post.id,
        )
      end

      it "does not allow category moderator to unsilence via unrelated reviewable" do
        reviewable.perform(category_mod, :disagree)

        expect(reviewable).to be_rejected
        expect(comment_poster.reload.silenced?).to eq(true)
      end
    end

    context "when the user was silenced by staff for unrelated reasons" do
      before do
        UserSilencer.silence(
          comment_poster,
          admin,
          silenced_till: 10.minutes.from_now,
          reason: "staff silenced for policy violation",
        )
      end

      it "does not allow category moderator to unsilence via disagreeing with flag" do
        reviewable.perform(category_mod, :disagree)

        expect(reviewable).to be_rejected
        expect(comment_poster.reload.silenced?).to eq(true)
      end
    end
  end
end
