# frozen_string_literal: true

RSpec.describe ReviewableFlaggedPost, type: :model do
  def pending_count
    ReviewableFlaggedPost.default_visible.pending.count
  end

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post)
  fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }

  it "sets `potential_spam` when a spam flag is added" do
    reviewable = PostActionCreator.off_topic(user, post).reviewable
    expect(reviewable.potential_spam?).to eq(false)
    PostActionCreator.spam(Fabricate(:user, refresh_auto_groups: true), post)
    expect(reviewable.reload.potential_spam?).to eq(true)
  end

  it "sets `potentially_illegal` when an illegal flag is added" do
    reviewable = PostActionCreator.off_topic(user, post).reviewable
    expect(reviewable.potentially_illegal?).to eq(false)
    PostActionCreator.illegal(Fabricate(:user, refresh_auto_groups: true), post)
    expect(reviewable.reload.potentially_illegal?).to eq(true)
  end

  describe "#actions_for" do
    it "requires classification for actions that restrict the flagged content or its author" do
      reviewable = PostActionCreator.spam(user, post).reviewable

      actions = reviewable.actions_for(moderator.guardian).to_a

      expect(actions.select(&:dsa_classification_required).map(&:server_action)).to contain_exactly(
        "agree_and_hide",
        "agree_and_edit",
        "delete_and_agree",
        "delete_and_ignore",
        "agree_and_suspend",
        "agree_and_silence",
        "delete_user",
        "delete_user_block",
      )
    end
  end

  describe "immediate author withdrawal and moderation" do
    fab!(:withdrawal_group, :group)
    fab!(:author, :user)

    before do
      withdrawal_group.add(author)
      SiteSetting.immediately_delete_own_posts_and_topics_allowed_groups = withdrawal_group.id.to_s
      SiteSetting.delete_removed_posts_after = 24
    end

    it "prevents author recovery when a moderator agrees and keeps a withdrawn reply deleted" do
      reply = create_post(topic: post.topic, user: author)
      reviewable = PostActionCreator.spam(user, reply).reviewable

      UserSilencer.silence(author, moderator, post_id: reply.id)
      PostDestroyer.new(author, reply.reload).destroy

      expect(reviewable.reload).to be_pending
      expect(Guardian.new(author.reload).can_recover_post?(reply.reload)).to eq(true)

      expect(reviewable.perform(moderator, :agree_and_keep_deleted)).to be_success

      expect(reviewable.reload).to be_approved
      expect(reply.reload).to be_trashed
      expect(reply.deleted_by_id).to eq(author.id)
      expect(Guardian.new(author.reload).can_recover_post?(reply)).to eq(false)
      expect(Guardian.new(moderator).can_recover_post?(reply)).to eq(true)
    end

    it "preserves author recovery when a moderator ignores the withdrawn reply's reviewable" do
      reply = create_post(topic: post.topic, user: author)
      reviewable = PostActionCreator.spam(user, reply).reviewable

      UserSilencer.silence(author, moderator, post_id: reply.id)
      PostDestroyer.new(author, reply.reload).destroy

      expect(reviewable.reload).to be_pending
      expect(reviewable.perform(moderator, :ignore_and_do_nothing)).to be_success

      expect(reviewable.reload).to be_ignored
      expect(reply.reload).to be_trashed
      expect(Guardian.new(author.reload).can_recover_post?(reply)).to eq(true)
    end

    it "clears the author recovery restriction when staff recover a withdrawn reply" do
      reply = create_post(topic: post.topic, user: author)
      reviewable = PostActionCreator.spam(user, reply).reviewable

      UserSilencer.silence(author, moderator, post_id: reply.id)
      PostDestroyer.new(author, reply.reload).destroy

      expect(reviewable.reload).to be_pending
      expect(reviewable.perform(moderator, :disagree_and_keep_deleted)).to be_success

      expect(Guardian.new(author.reload).can_recover_post?(reply.reload)).to eq(false)

      PostDestroyer.new(moderator, reply.reload).recover

      expect(reply.reload).not_to be_trashed
      expect(reply.custom_fields[PostDestroyer::AUTHOR_RECOVERY_REVOKED]).to be_nil

      UserSilencer.unsilence(author, moderator)

      PostDestroyer.new(author.reload, reply.reload).destroy

      expect(reply.reload).to be_trashed
      expect(Guardian.new(author.reload).can_recover_post?(reply)).to eq(true)

      PostDestroyer.new(author, reply).recover

      expect(reply.reload).not_to be_trashed
    end

    it "prevents author recovery after a moderator rejects and keeps a withdrawn reply deleted" do
      reply = create_post(topic: post.topic, user: author)
      reviewable = PostActionCreator.spam(user, reply).reviewable

      UserSilencer.silence(author, moderator, post_id: reply.id)

      expect(reviewable.reload).to be_pending

      PostDestroyer.new(author, reply.reload).destroy

      expect(reply.reload).to be_trashed
      expect(reply.deleted_by_id).to eq(author.id)
      expect(reviewable.reload).to be_pending

      author_guardian = Guardian.new(author.reload)

      expect(author_guardian.can_recover_post?(reply)).to eq(true)

      expect(reviewable.perform(moderator, :disagree_and_keep_deleted)).to be_success

      expect(reviewable.reload).to be_rejected
      expect(reply.reload).to be_trashed

      expect(author_guardian.can_recover_post?(reply)).to eq(false)
      expect(Guardian.new(moderator).can_recover_post?(reply)).to eq(true)
    end
  end

  describe "actions" do
    let!(:result) { PostActionCreator.spam(user, post) }
    let(:reviewable) { result.reviewable }
    let(:score) { result.reviewable_score }
    let(:guardian) { Guardian.new(moderator) }

    it "keeps the spam flag pending and the author unsuspended when post deletion is forbidden" do
      SiteSetting.tos_topic_id = post.topic_id

      expect do
        reviewable.perform(
          moderator,
          :agree_and_suspend,
          reason: "spam",
          suspend_until: 2.days.from_now,
          post_action: "delete",
        )
      end.to raise_error(Discourse::InvalidAccess)

      expect(reviewable.reload).to be_pending
      expect(score.reload).to be_pending
      expect(post.user.reload).not_to be_suspended
      expect(post.reload).not_to be_trashed
      expect(
        UserHistory.where(action: UserHistory.actions[:suspend_user], target_user_id: post.user_id),
      ).to be_empty
    end

    it "disagrees with flags without restoring a soft-deleted post" do
      post.update!(hidden: true)
      post.trash!

      reviewable.perform(moderator, :disagree_and_keep_deleted)

      expect(reviewable.reload).to be_rejected
      expect(score.reload).to be_disagreed
      expect(post.reload).to be_trashed
      expect(post).to be_hidden
    end

    describe "actions_for" do
      it "returns appropriate defaults" do
        actions = reviewable.actions_for(guardian)
        expect(actions.has?(:agree_and_hide)).to eq(true)
        expect(actions.has?(:agree_and_keep)).to eq(true)
        expect(actions.has?(:agree_and_edit)).to eq(true)
        expect(actions.has?(:agree_and_keep_hidden)).to eq(false)
        expect(actions.has?(:agree_and_silence)).to eq(true)
        expect(actions.has?(:agree_and_suspend)).to eq(true)
        expect(actions.has?(:delete_user)).to eq(true)
        expect(actions.has?(:delete_user_block)).to eq(true)
        expect(actions.has?(:disagree)).to eq(true)
        expect(actions.has?(:ignore_and_do_nothing)).to eq(true)
        expect(actions.has?(:delete_and_ignore)).to eq(true)
        expect(actions.has?(:delete_and_ignore_replies)).to eq(false)
        expect(actions.has?(:delete_and_agree)).to eq(true)
        expect(actions.has?(:delete_and_replies)).to eq(false)

        expect(actions.has?(:disagree_and_restore)).to eq(false)
      end

      it "doesn't include deletes for category topics" do
        c = Fabricate(:category_with_definition)
        flag = PostActionCreator.spam(user, c.topic.posts.first).reviewable
        actions = flag.actions_for(guardian)
        expect(actions.has?(:delete_and_ignore)).to eq(false)
        expect(actions.has?(:delete_and_ignore_replies)).to eq(false)
        expect(actions.has?(:delete_and_agree)).to eq(false)
        expect(actions.has?(:delete_and_replies)).to eq(false)
      end

      it "changes `agree_and_keep` to `agree_and_keep_hidden` if it's been hidden" do
        post.hidden = true
        actions = reviewable.actions_for(guardian)
        expect(actions.has?(:agree_and_keep)).to eq(false)
        expect(actions.has?(:agree_and_edit)).to eq(false)
        expect(actions.has?(:agree_and_keep_hidden)).to eq(true)
      end

      it "does not return post visibility or delete actions if the post is user deleted" do
        post.update!(user_deleted: true, reply_count: 3)

        actions = reviewable.actions_for(guardian)

        expect(actions.has?(:agree_and_keep_deleted)).to eq(true)
        expect(actions.has?(:agree_and_keep)).to eq(false)
        expect(actions.has?(:agree_and_keep_hidden)).to eq(false)
        expect(actions.has?(:agree_and_edit)).to eq(false)
        expect(actions.has?(:delete_and_agree)).to eq(false)
        expect(actions.has?(:delete_and_agree_replies)).to eq(false)
        expect(actions.has?(:delete_and_ignore)).to eq(false)
        expect(actions.has?(:delete_and_ignore_replies)).to eq(false)
      end

      it "returns an unsilence action without restore actions if a silenced user deleted the flagged post" do
        post.update!(hidden: true, user_deleted: true)
        UserSilencer.silence(post.user, moderator, post_id: post.id)

        actions = reviewable.actions_for(guardian)

        expect(actions.has?(:agree_and_keep_deleted)).to eq(true)
        expect(actions.has?(:unsilence_user_and_ignore)).to eq(true)
        expect(actions.has?(:agree_and_silence)).to eq(false)
        expect(actions.has?(:agree_and_keep_hidden)).to eq(false)
        expect(actions.has?(:agree_and_restore)).to eq(false)
        expect(actions.has?(:disagree_and_restore)).to eq(false)
      end

      it "returns ignore without restore actions if a suspended user deleted the flagged post" do
        post.update!(hidden: true, user_deleted: true)
        UserSuspender.new(
          post.user,
          suspended_till: 5.days.from_now,
          reason: "spam",
          by_user: moderator,
          post_id: post.id,
        ).suspend

        actions = reviewable.actions_for(guardian)

        expect(actions.has?(:ignore_and_do_nothing)).to eq(true)
        expect(actions.has?(:agree_and_restore)).to eq(false)
        expect(actions.has?(:disagree_and_restore)).to eq(false)
      end

      it "returns delete replies options if there are replies" do
        post.update(reply_count: 3)
        expect(reviewable.actions_for(guardian).has?(:delete_and_agree_replies)).to eq(true)
      end

      it "returns appropriate actions for a hidden post" do
        post.update(hidden: true, hidden_at: Time.now)
        expect(reviewable.actions_for(guardian).has?(:agree_and_hide)).to eq(false)
        expect(reviewable.actions_for(guardian).has?(:disagree_and_restore)).to eq(true)
      end

      it "omits penalty options for a non-regular user" do
        post.user.update(moderator: true)
        expect(reviewable.actions_for(guardian).has?(:agree_and_silence)).to eq(false)
        expect(reviewable.actions_for(guardian).has?(:agree_and_suspend)).to eq(false)
      end

      it "doesn't return the silence action if the user is already silenced" do
        UserSilencer.silence(post.user, moderator, post_id: post.id)

        actions = reviewable.actions_for(guardian)

        expect(actions.has?(:agree_and_silence)).to eq(false)
        expect(actions.has?(:agree_and_suspend)).to eq(true)
      end

      it "doesn't return the suspend action if the user is already suspended" do
        post.user.update!(suspended_till: 1.year.from_now, suspended_at: Time.zone.now)

        actions = reviewable.actions_for(guardian)

        expect(actions.has?(:agree_and_suspend)).to eq(false)
        expect(actions.has?(:agree_and_silence)).to eq(true)
      end

      it "offers flag resolution without visibility or delete actions for soft-deleted posts" do
        post.update!(reply_count: 3)
        post.trash!

        [false, true].each do |hidden|
          post.update!(hidden: hidden)

          actions = reviewable.actions_for(guardian)

          expect(actions.to_a.map(&:server_action)).to contain_exactly(
            "agree_and_keep_deleted",
            "disagree_and_keep_deleted",
            "ignore_and_do_nothing",
            "agree_and_silence",
            "agree_and_suspend",
            "delete_user",
            "delete_user_block",
          )
        end
      end

      context "when flagged as potential_spam" do
        before { reviewable.update!(potential_spam: true, potentially_illegal: false) }

        it "excludes delete action if the reviewer cannot delete the user" do
          post.user.user_stat.update!(
            first_post_created_at: 1.year.ago,
            post_count: User::MAX_STAFF_DELETE_POST_COUNT + 1,
          )

          expect(reviewable.actions_for(guardian).has?(:delete_user)).to be false
          expect(reviewable.actions_for(guardian).has?(:delete_user_block)).to be false
        end

        it "includes delete actions if the reviewer can delete the user" do
          expect(reviewable.actions_for(guardian).has?(:delete_user)).to be true
          expect(reviewable.actions_for(guardian).has?(:delete_user_block)).to be true
        end
      end

      context "when flagged as illegal" do
        before { reviewable.update(potential_spam: false, potentially_illegal: true) }

        it "excludes delete action if the reviewer cannot delete the user" do
          post.user.user_stat.update!(
            first_post_created_at: 1.year.ago,
            post_count: User::MAX_STAFF_DELETE_POST_COUNT + 1,
          )

          expect(reviewable.actions_for(guardian).has?(:delete_user)).to be false
          expect(reviewable.actions_for(guardian).has?(:delete_user_block)).to be false
        end

        it "includes delete actions if the reviewer can delete the user" do
          expect(reviewable.actions_for(guardian).has?(:delete_user)).to be true
          expect(reviewable.actions_for(guardian).has?(:delete_user_block)).to be true
        end
      end

      context "for ignore_and_do_nothing" do
        it "does not return `ignore_and_do_nothing` when post is hidden" do
          post.update(hidden: true)

          expect(reviewable.actions_for(guardian).has?(:ignore_and_do_nothing)).to eq(false)
        end

        it "returns `ignore_and_do_nothing` if the acting user is system" do
          post.update(hidden: true)
          system_guardian = Guardian.new(Discourse.system_user)

          expect(reviewable.actions_for(system_guardian).has?(:ignore_and_do_nothing)).to eq(true)
        end
      end
    end

    it "agree_and_keep agrees with the flags and keeps the post" do
      reviewable.perform(moderator, :agree_and_keep)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post).not_to be_hidden
    end

    it "agree_and_keep agrees with the flags and edits the post" do
      reviewable.perform(moderator, :agree_and_keep)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post).not_to be_hidden
    end

    it "agree_and_keep keeps flags rejected in an earlier review rejected" do
      reviewable.perform(moderator, :disagree)
      new_score =
        PostActionCreator.inappropriate(
          Fabricate(:user, refresh_auto_groups: true),
          post,
        ).reviewable_score

      reviewable.reload.perform(moderator, :agree_and_keep)

      expect(score.reload).to be_disagreed
      expect(new_score.reload).to be_agreed
    end

    describe "with reviewable claiming enabled" do
      fab!(:claimed) { Fabricate(:reviewable_claimed_topic, topic: post.topic, user: moderator) }

      before { SiteSetting.reviewable_claiming = "required" }

      it "clears the claimed topic on resolve" do
        reviewable.perform(moderator, :agree_and_keep)

        expect(reviewable).to be_approved
        expect(score.reload).to be_agreed
        expect(post).not_to be_hidden
        expect(ReviewableClaimedTopic.where(topic_id: post.topic.id).exists?).to eq(false)
        expect(reviewable.history.unclaimed.size).to eq(1)
      end

      it "does not log history or publish when the topic was not claimed" do
        claimed.destroy!

        messages =
          MessageBus.track_publish("/reviewable_claimed") do
            reviewable.perform(moderator, :agree_and_keep)
          end

        expect(reviewable.history.unclaimed).to be_empty
        expect(messages).to be_empty
      end

      it "publishes reviewable_claimed message with user data when claim is removed" do
        messages =
          MessageBus.track_publish("/reviewable_claimed") do
            reviewable.perform(moderator, :agree_and_keep)
          end

        expect(messages.size).to eq(1)
        message = messages.first

        expect(message.data[:topic_id]).to eq(post.topic.id)
        expect(message.data[:claimed]).to eq(false)
        expect(message.data[:user]).to be_present
        expect(message.data[:user][:id]).to eq(moderator.id)
        expect(message.data[:user][:username]).to eq(moderator.username)
      end
    end

    it "agree_and_suspend agrees with the flags and keeps the post" do
      reviewable.perform(
        moderator,
        :agree_and_suspend,
        reason: "spam",
        suspend_until: 2.days.from_now,
      )
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post).not_to be_hidden
      expect(post.user.reload).to be_suspended
    end

    it "agree_and_silence agrees with the flags and keeps the post" do
      reviewable.perform(
        moderator,
        :agree_and_silence,
        reason: "spam",
        silenced_till: 2.days.from_now,
      )
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post).not_to be_hidden
      expect(post.user.reload).to be_silenced
    end

    it "agree_and_hide agrees with the flags and hides the post" do
      reviewable.perform(moderator, :agree_and_hide)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post).to be_hidden
    end

    it "agree_and_restore agrees with the flags and restores the post" do
      post.update(user_deleted: true)
      reviewable.perform(moderator, :agree_and_restore)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post.user_deleted?).to eq(false)
    end

    it "supports deleting a spammer" do
      reviewable.perform(moderator, :delete_user)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post.reload.deleted_at).to be_present
      expect(User.find_by(id: reviewable.target_created_by_id)).to be_blank
    end

    it "sends email when deleting a spammer" do
      SiteSetting.simple_email_subject = true
      expect { reviewable.perform(moderator, :delete_user) }.to change {
        ActionMailer::Base.deliveries.count
      }
      expect(ActionMailer::Base.deliveries.last.subject).to include(
        I18n.t("user_notifications.account_deleted.subject_template_improved"),
      )
    end

    it "supports deleting and blocking a spammer" do
      reviewable.perform(moderator, :delete_user_block)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post.reload.deleted_at).to be_present
      expect(User.find_by(id: reviewable.target_created_by_id)).to be_blank
    end

    it "sends email when deleting and blocking a spammer" do
      SiteSetting.simple_email_subject = true
      expect { reviewable.perform(moderator, :delete_user_block) }.to change {
        ActionMailer::Base.deliveries.count
      }
      expect(ActionMailer::Base.deliveries.last.subject).to include(
        I18n.t("user_notifications.account_deleted.subject_template_improved"),
      )
    end

    it "ignores the flags" do
      reviewable.perform(moderator, :ignore_and_do_nothing)
      expect(reviewable).to be_ignored
      expect(score.reload).to be_ignored
    end

    it "delete_and_ignore ignores the flags and deletes post" do
      reviewable.perform(moderator, :delete_and_ignore)
      expect(reviewable).to be_ignored
      expect(score.reload).to be_ignored
      expect(post.reload.deleted_at).to be_present
    end

    it "delete_and_ignore_replies ignores the flags and deletes post + replies" do
      reply = create_reply(post)
      nested_reply = create_reply(reply)
      post.reload

      reviewable.perform(moderator, :delete_and_ignore_replies)
      expect(reviewable).to be_ignored
      expect(score.reload).to be_ignored
      expect(post.reload.deleted_at).to be_present
      expect(reply.reload.deleted_at).to be_present
      expect(nested_reply.reload.deleted_at).to be_present
    end

    it "delete_and_agree agrees with the flags and deletes post" do
      reviewable.perform(moderator, :delete_and_agree)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post.reload.deleted_at).to be_present
    end

    it "delete_and_agree_replies agrees w/ the flags and deletes post + replies" do
      reply = create_reply(post)
      nested_reply = create_reply(reply)
      post.reload

      reviewable.perform(moderator, :delete_and_agree_replies)
      expect(reviewable).to be_approved
      expect(score.reload).to be_agreed
      expect(post.reload.deleted_at).to be_present
      expect(reply.reload.deleted_at).to be_present
      expect(nested_reply.reload.deleted_at).to be_present
    end

    it "delete_and_ignore_replies links the staff action log to the reviewable" do
      create_reply(post)
      post.reload

      expect { reviewable.perform(moderator, :delete_and_ignore_replies) }.to change {
        UserHistory.where(
          action: UserHistory.actions[:delete_topic],
          reviewable_id: reviewable.id,
        ).count
      }.by(1)
    end

    it "delete_and_agree_replies links the staff action log to the reviewable" do
      create_reply(post)
      post.reload

      expect { reviewable.perform(moderator, :delete_and_agree_replies) }.to change {
        UserHistory.where(
          action: UserHistory.actions[:delete_topic],
          reviewable_id: reviewable.id,
        ).count
      }.by(1)
    end

    it "disagrees with the flags" do
      reviewable.perform(moderator, :disagree)
      expect(reviewable).to be_rejected
      expect(score.reload).to be_disagreed
    end

    it "disagrees with the flags and restores the post" do
      post.update(hidden: true, hidden_at: Time.now)
      reviewable.perform(moderator, :disagree_and_restore)
      expect(reviewable).to be_rejected
      expect(score.reload).to be_disagreed
      expect(post.user_deleted?).to eq(false)
      expect(post.hidden?).to eq(false)
    end
  end

  describe "pending count" do
    it "increments the numbers correctly" do
      expect(pending_count).to eq(0)

      result = PostActionCreator.off_topic(user, post)
      expect(pending_count).to eq(1)

      result.reviewable.perform(Discourse.system_user, :disagree)
      expect(pending_count).to eq(0)
    end

    it "respects `reviewable_default_visibility`" do
      Reviewable.set_priorities(high: 7.5)
      SiteSetting.reviewable_default_visibility = "high"
      expect(pending_count).to eq(0)

      PostActionCreator.off_topic(user, post)
      expect(pending_count).to eq(0)

      PostActionCreator.spam(moderator, post)
      expect(pending_count).to eq(1)
    end

    it "resets counts when a topic is deleted" do
      PostActionCreator.off_topic(user, post)
      expect(pending_count).to eq(1)

      PostDestroyer.new(moderator, post).destroy
      expect(pending_count).to eq(0)
    end

    it "does not review non-human users" do
      post = create_post(user: Discourse.system_user)
      reviewable = PostActionCreator.off_topic(user, post).reviewable
      expect(reviewable).to be_blank
      expect(pending_count).to eq(0)
    end

    it "ignores handled flags" do
      post = create_post
      reviewable = PostActionCreator.off_topic(user, post).reviewable
      expect(post.hidden).to eq(false)
      expect(post.hidden_at).to be_blank

      reviewable.perform(moderator, :ignore_and_do_nothing)
      expect(pending_count).to eq(0)

      post.reload
      expect(post.hidden).to eq(false)
      expect(post.hidden_at).to be_blank

      post.hide!(PostActionType.types[:off_topic])

      post.reload
      expect(post.hidden).to eq(true)
      expect(post.hidden_at).to be_present
    end
  end

  describe "#perform" do
    context "when sending moderation notices" do
      let(:rule) do
        {
          "ground" => "Community Guidelines: Q&A [labels]",
          "explanation" => "Use file_names and leave :smile: and &lt; as text.",
        }
      end
      let(:classification) do
        { community_rule: rule, category: DsaStatementOfRecord::TERMS_VIOLATION_CATEGORY }
      end
      let(:flag_reason) { I18n.t("flag_reasons.inappropriate", base_path: Discourse.base_path) }
      let(:paragraph) { "The moderator based this decision on the following guideline:" }
      let(:reply_paragraph) do
        "The moderator based the decision to remove the original post on the following guideline:"
      end

      before do
        enable_dsa_reporting(community_rules: [rule])
        SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      end

      def existing_notice(
        type:,
        recipient: post.user,
        flag_reason: self.flag_reason,
        reply: nil,
        appeal: true
      )
        options = {
          url: post.url,
          edit_delay: SiteSetting.cooldown_minutes_after_hiding_posts,
          flagged_post_raw_content: post.raw,
          flagged_post_response_raw_content: reply&.raw,
          flag_reason:,
        }
        if appeal
          options.merge!(
            body_suffix_key: "system_messages.moderation_appeal_instructions",
            email: "appeals@example.com",
          )
        end

        SystemMessage.create(recipient, type, options)
      end

      def expect_notice(args:, baseline:, paragraph: nil)
        Jobs::SendSystemMessage.new.perform(args)
        notice = Post.last

        raw = notice.raw
        if paragraph
          details = Nokogiri::HTML5.fragment(notice.cooked).css("details").sole
          expect(details["open"]).to be_nil
          expect(details.at_css("summary").text).to eq(rule.fetch("ground"))
          expect(details.at_css("p").text).to eq(rule.fetch("explanation"))
          intro = details.previous_element
          expect(intro.text).to eq(paragraph)
          expect(intro.previous_element.at_css("a")["href"]).to eq(
            "#{Discourse.base_url}/guidelines",
          )
          expect(details.next_element.text).to eq(
            "To appeal this decision, contact appeals@example.com",
          )
          expect(details.next_element.next_element).to be_nil
          raw = raw.sub(%r{\n\n#{Regexp.escape(paragraph)}\n\n<details\b.*?</details>}m, "")
        end

        expect(raw).to eq(baseline.raw)
        expect(notice.topic.title).to eq(baseline.topic.title)
        expect(notice.topic.allowed_users).to match_array(baseline.topic.allowed_users)
        notice
      end

      it "adds the selected rule and explanation to the hiding notice for agree_and_hide" do
        baseline = existing_notice(type: :post_hidden)
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :agree_and_hide, dsa_classification: classification)

        expect_notice(args: Jobs::SendSystemMessage.jobs.sole["args"].first, baseline:, paragraph:)
      end

      it "uses the ordinary email excerpt for a moderation notice" do
        SiteSetting.post_excerpts_in_emails = true
        SiteSetting.post_excerpt_maxlength = 40
        NotificationEmailer.enable
        author = post.user
        author.user_option.update!(email_messages_level: UserOption.email_level_types[:always])
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear
        Jobs::PostAlert.clear
        Jobs::UserEmail.clear

        reviewable.perform(moderator, :agree_and_hide, dsa_classification: classification)
        Jobs::SendSystemMessage.drain
        Jobs::PostAlert.drain
        Jobs::UserEmail.drain

        mail = ActionMailer::Base.deliveries.sole
        excerpt = Nokogiri::HTML5.fragment(mail.html_part.decoded).at_css(".post-wrapper.excerpt")
        expect(excerpt.text).not_to include(rule.fetch("ground"))
        expect(mail.text_part.decoded).to include(Post.last.raw)
      end

      it "includes the selected rule only in the suspension email for the reviewed account" do
        SiteSetting.dsa_moderation_appeal_email = ""
        author = post.user
        other_user = Fabricate(:user)
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::CriticalUserEmail.clear

        reviewable.perform(
          moderator,
          :agree_and_suspend,
          reason: "Repeated violations",
          suspend_until: 2.days.from_now,
          other_user_ids: [other_user.id],
          dsa_classification: classification,
        )
        Jobs::CriticalUserEmail.drain

        messages = ActionMailer::Base.deliveries.index_by { |mail| mail.to.sole }
        expect(messages.keys).to contain_exactly(author.email, other_user.email)
        primary_mail = messages.fetch(author.email)
        expect(primary_mail.text_part.decoded).to include(
          rule.fetch("ground"),
          rule.fetch("explanation"),
        )
        quote = Nokogiri::HTML5.fragment(primary_mail.html_part.decoded).at_css("blockquote")
        expect(quote.text).to include(rule.fetch("ground"), rule.fetch("explanation"))
        expect(quote.previous_element.previous_element.text).to include("For additional guidance")
        expect(quote.xpath("following-sibling::p")).to be_empty
        expect(primary_mail.text_part.decoded.rstrip).to end_with(rule.fetch("explanation"))
        expect(messages.fetch(other_user.email).text_part.decoded).not_to include(
          rule.fetch("ground"),
        )
      end

      it "appends the rule to an existing translation when there is no appeal address" do
        SiteSetting.dsa_moderation_appeal_email = ""
        SiteSetting.allowed_user_locales = "fr"
        post.user.update!(locale: "fr")
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :agree_and_hide, dsa_classification: classification)
        Jobs::SendSystemMessage.drain

        notice = Nokogiri::HTML5.fragment(Post.last.cooked)
        details = notice.at_css("details")
        expect(details.at_css("summary").text).to eq(rule.fetch("ground"))
        expect(details.previous_element.previous_element.at_css("a")["href"]).to eq(
          "#{Discourse.base_url}/guidelines",
        )
        expect(details.next_element).to be_nil
      end

      it "keeps custom notice copy and includes the selected rule before the appeal" do
        TranslationOverride.upsert!(
          "en",
          "system_messages.post_hidden.text_body_template",
          "Custom message: %{flag_reason}\n\n[Read the rules](%{base_url}/guidelines)",
        )
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :agree_and_hide, dsa_classification: classification)
        Jobs::SendSystemMessage.drain

        notice = Nokogiri::HTML5.fragment(Post.last.cooked)
        expect(notice.element_children.map { |node| node.text.squish }).to eq(
          [
            Nokogiri::HTML5.fragment(PrettyText.cook("Custom message: #{flag_reason}")).text.strip,
            "Read the rules",
            paragraph,
            "#{rule.fetch("ground")}#{rule.fetch("explanation")}",
            "To appeal this decision, contact appeals@example.com",
          ],
        )
      end

      it "adds the selected rule and explanation to the removal notice for delete_and_agree" do
        post.update!(raw: "I am documenting the %{moderation_guideline} translation variable.")
        baseline = existing_notice(type: :flags_agreed_and_post_deleted)
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :delete_and_agree, dsa_classification: classification)

        expect_notice(args: Jobs::SendSystemMessage.jobs.sole["args"].first, baseline:, paragraph:)
      end

      it "preserves literal code from a removed post without consuming the guideline" do
        raw = <<~MARKDOWN.chomp
          ```ruby
          puts "hello"
          ```

          <details class="moderation-guideline"><summary>Example title</summary><p>Example text</p></details>
        MARKDOWN
        post.update!(raw:)
        NotificationEmailer.enable
        post.user.user_option.update!(email_messages_level: UserOption.email_level_types[:always])
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear
        Jobs::PostAlert.clear
        Jobs::UserEmail.clear

        reviewable.perform(moderator, :delete_and_agree, dsa_classification: classification)
        Jobs::SendSystemMessage.drain
        Jobs::PostAlert.drain
        Jobs::UserEmail.drain

        notice = Nokogiri::HTML5.fragment(Post.last.cooked)
        expect(notice.at_css("pre code").text.chomp).to eq(raw)
        details = notice.css("details").sole
        expect(details.at_css("summary").text).to eq(rule.fetch("ground"))
        expect(details.previous_element.previous_element.text).to include("Please review")
        expect(details.next_element.text).to include("To appeal this decision")

        mail = ActionMailer::Base.deliveries.sole
        html = Nokogiri::HTML5.fragment(mail.html_part.decoded)
        expect(html.at_css("pre code").text.chomp).to eq(raw)
        expect(html.text).to include(rule.fetch("ground"))
        expect(mail.text_part.decoded).to include(Post.last.raw)
      end

      it "adds the selected rule and explanation to the removal notice for delete_and_ignore" do
        baseline = existing_notice(type: :flags_agreed_and_post_deleted)
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :delete_and_ignore, dsa_classification: classification)

        expect_notice(args: Jobs::SendSystemMessage.jobs.sole["args"].first, baseline:, paragraph:)
      end

      it "explains that the original post violated the rule in reply notices for delete_and_agree_replies" do
        reply =
          PostCreator.create!(
            Fabricate(:user),
            topic_id: post.topic_id,
            reply_to_post_number: post.post_number,
            raw: "Please keep the discussion respectful.",
          )
        post.reload
        baseline = existing_notice(type: :flags_agreed_and_post_deleted)
        responder_reason =
          I18n.t("flag_reasons.responder.inappropriate", base_path: Discourse.base_path)
        responder_baseline =
          existing_notice(
            type: :flags_agreed_and_post_deleted_for_responders,
            recipient: reply.user,
            flag_reason: responder_reason,
            reply:,
          )
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        SiteSetting.notify_users_after_responses_deleted_on_flagged_post = true
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :delete_and_agree_replies, dsa_classification: classification)

        notices = Jobs::SendSystemMessage.jobs.map { |job| job["args"].first }
        expect(notices.size).to eq(2)
        expect_notice(
          args: notices.find { |notice| notice["user_id"] == post.user_id },
          baseline:,
          paragraph:,
        )
        expect_notice(
          args: notices.find { |notice| notice["user_id"] == reply.user_id },
          baseline: responder_baseline,
          paragraph: reply_paragraph,
        )
      end

      it "explains that the original post violated the rule in reply notices for delete_and_ignore_replies" do
        reply =
          PostCreator.create!(
            Fabricate(:user),
            topic_id: post.topic_id,
            reply_to_post_number: post.post_number,
            raw: "Please keep the discussion respectful.",
          )
        post.reload
        baseline = existing_notice(type: :flags_agreed_and_post_deleted)
        responder_reason =
          I18n.t("flag_reasons.responder.inappropriate", base_path: Discourse.base_path)
        responder_baseline =
          existing_notice(
            type: :flags_agreed_and_post_deleted_for_responders,
            recipient: reply.user,
            flag_reason: responder_reason,
            reply:,
          )
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        SiteSetting.notify_users_after_responses_deleted_on_flagged_post = true
        Jobs::SendSystemMessage.clear

        reviewable.perform(
          moderator,
          :delete_and_ignore_replies,
          dsa_classification: classification,
        )

        notices = Jobs::SendSystemMessage.jobs.map { |job| job["args"].first }
        expect(notices.size).to eq(2)
        expect_notice(
          args: notices.find { |notice| notice["user_id"] == post.user_id },
          baseline:,
          paragraph:,
        )
        expect_notice(
          args: notices.find { |notice| notice["user_id"] == reply.user_id },
          baseline: responder_baseline,
          paragraph: reply_paragraph,
        )
      end

      it "keeps the rule outside quoted code in a translated reply notice" do
        SiteSetting.allowed_user_locales = "zh_CN"
        SiteSetting.notify_users_after_responses_deleted_on_flagged_post = true
        original_code = "```ruby\nputs :hello"
        post.update!(raw: original_code)
        responder = Fabricate(:user, locale: "zh_CN")
        PostCreator.create!(
          responder,
          topic_id: post.topic_id,
          reply_to_post_number: post.post_number,
          raw: "Please keep the discussion respectful.",
        )
        post.reload
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :delete_and_agree_replies, dsa_classification: classification)

        responder_job =
          Jobs::SendSystemMessage.jobs.find { |job| job["args"].first["user_id"] == responder.id }
        Jobs::SendSystemMessage.new.perform(responder_job["args"].first)
        notice = Nokogiri::HTML5.fragment(Post.last.cooked)
        expect(notice.css("pre code").map { |code| code.text.chomp }).to eq(
          [original_code, "Please keep the discussion respectful."],
        )
        details = notice.css("details").sole
        expect(details.at_css("summary").text).to eq(rule.fetch("ground"))
        expect(details.previous_element.previous_element.at_css("a")["href"]).to end_with(
          "/guidelines",
        )
        expect(details.next_element.at_css("a")["href"]).to eq("mailto:appeals@example.com")
      end

      it "adds the selected rule and explanation to the notice when a post is hidden again" do
        post.update!(hidden_at: 1.day.ago)
        baseline = existing_notice(type: :post_hidden_again)
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :agree_and_hide, dsa_classification: classification)

        expect_notice(args: Jobs::SendSystemMessage.jobs.sole["args"].first, baseline:, paragraph:)
      end

      it "ignores a supplied classification when DSA reporting is disabled" do
        SiteSetting.dsa_reporting_enabled = false
        baseline = existing_notice(type: :post_hidden, appeal: false)
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :agree_and_hide, dsa_classification: classification)

        expect_notice(args: Jobs::SendSystemMessage.jobs.sole["args"].first, baseline:)
      end

      it "keeps appeal instructions when DSA is enabled but no rule is selected" do
        baseline = existing_notice(type: :post_hidden)
        reviewable = PostActionCreator.inappropriate(user, post).reviewable
        Jobs::SendSystemMessage.clear

        reviewable.perform(moderator, :agree_and_hide)

        expect_notice(args: Jobs::SendSystemMessage.jobs.sole["args"].first, baseline:)
      end
    end

    context "when performing agree_and_edit on a flagged post reviewable" do
      fab!(:flagged, :reviewable_flagged_post)

      it "approves the flagged post reviewable through agree_and_edit using the author's saved revision" do
        PostRevisor.new(flagged.post).revise!(
          flagged.post.user,
          { raw: "The author corrected this flagged post." },
          force_new_version: true,
        )
        revision = flagged.post.revisions.last

        result = flagged.perform(moderator, :agree_and_edit, post_version: revision.number)

        expect(result).to be_success
        expect(result.post_revision).to eq(revision)
        expect(flagged.reload).to be_approved
      end

      it "rejects agree_and_edit on a flagged post reviewable when the revision predates its latest flag" do
        PostRevisor.new(flagged.post).revise!(
          moderator,
          raw: "The moderator corrected this post before the latest flag.",
        )
        revision = flagged.post.revisions.last
        freeze_time 1.minute.from_now
        flagged.add_score(Fabricate(:user), PostActionType.types[:spam])

        expect do
          flagged.perform(moderator, :agree_and_edit, post_version: revision.number)
        end.to raise_error(Discourse::InvalidParameters)

        expect(flagged.reload).to be_pending
      end
    end

    it "creates no statement for a flagged post deletion when the dsa_reporting_enabled site setting is disabled" do
      flagged = Fabricate(:reviewable_flagged_post)
      SiteSetting.dsa_reporting_enabled = false

      expect { expect(flagged.perform(moderator, :delete_and_agree)).to be_success }.not_to change(
        DsaStatementOfRecord,
        :count,
      )
    end

    context "when the dsa_reporting_enabled site setting is enabled" do
      fab!(:admin)
      fab!(:post)
      fab!(:reviewable) { PostActionCreator.spam(user, post).reviewable }

      before do
        freeze_time
        enable_dsa_reporting
      end

      it "creates no statement when unsilence_user handles the flagged post reviewable" do
        post.update!(hidden: true, user_deleted: true)
        UserSilencer.silence(post.user, admin, post_id: post.id)

        expect { expect(reviewable.perform(admin, :unsilence_user)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when unsilence_user_and_ignore handles the flagged post reviewable" do
        post.update!(hidden: true, user_deleted: true)
        UserSilencer.silence(post.user, admin, post_id: post.id)

        expect {
          expect(reviewable.perform(admin, :unsilence_user_and_ignore)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when a flagged post suspension fails" do
        expect {
          expect(
            reviewable.perform(admin, :agree_and_suspend, reason: "Spam", suspend_until: "invalid"),
          ).not_to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when agree_and_keep handles the flagged post reviewable" do
        expect { expect(reviewable.perform(admin, :agree_and_keep)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a statement when agree_and_hide handles the flagged post reviewable" do
        expect { reviewable.perform(admin, :agree_and_hide) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "Access to the flagged post was disabled.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end

      it "records a fully automated decision when a bot agrees with a flagged post and hides it" do
        bot = Fabricate(:bot)

        expect { reviewable.perform(bot, :agree_and_hide, guardian: admin.guardian) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "Access to the flagged post was disabled.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_FULLY",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end

      it "records an indefinite restriction when a moderator agrees with a flagged post and permanently suspends its author" do
        expect {
          reviewable.perform(
            admin,
            :agree_and_suspend,
            reason: "Spam",
            suspend_until: 1000.years.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged post was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => post.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
        )
      end

      it "records an indefinite restriction when a moderator agrees with a flagged post and permanently silences its author" do
        expect {
          reviewable.perform(
            admin,
            :agree_and_silence,
            reason: "Spam",
            silenced_till: 1000.years.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" =>
            "The author of the flagged post had their ability to participate restricted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => post.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_provision" => "DECISION_PROVISION_PARTIAL_SUSPENSION",
        )
      end

      it "records a statement when agree_and_keep_hidden handles the flagged post reviewable" do
        post.update!(hidden: true)

        expect { reviewable.perform(admin, :agree_and_keep_hidden) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "Access to the flagged post was disabled.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end

      it "records a statement when agree_and_keep_deleted handles the flagged post reviewable" do
        post.trash!(admin)

        expect { reviewable.perform(admin, :agree_and_keep_deleted) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged post was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "creates no statement when agree_and_restore handles the flagged post reviewable" do
        post.update!(user_deleted: true)

        expect {
          expect(reviewable.perform(admin, :agree_and_restore)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when disagree handles the flagged post reviewable" do
        expect { expect(reviewable.perform(admin, :disagree)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when disagree_and_restore handles the flagged post reviewable" do
        post.update!(hidden: true)

        expect {
          expect(reviewable.perform(admin, :disagree_and_restore)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when disagree_and_keep_deleted handles the flagged post reviewable" do
        post.trash!(admin)

        expect {
          expect(reviewable.perform(admin, :disagree_and_keep_deleted)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when ignore handles the flagged post reviewable" do
        expect { expect(reviewable.perform(admin, :ignore)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when ignore_and_do_nothing handles the flagged post reviewable" do
        expect {
          expect(reviewable.perform(admin, :ignore_and_do_nothing)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "records a statement when delete_and_agree handles the flagged post reviewable" do
        expect { reviewable.perform(admin, :delete_and_agree) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged post was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "records a statement when delete_and_ignore handles the flagged post reviewable" do
        expect { reviewable.perform(admin, :delete_and_ignore) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged post was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "records a statement when agree_and_edit handles the flagged post reviewable" do
        post.revise(admin, raw: "The moderator corrected this flagged post.")

        expect {
          reviewable.perform(admin, :agree_and_edit, post_version: post.reload.version)
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged post was edited.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_OTHER"],
          "decision_visibility_other" => "Content edited",
        )
      end

      it "records the flagged post author suspension when additional users are suspended" do
        author = post.user
        author.update!(created_at: 4.days.ago)
        same_date_user = Fabricate(:user, created_at: author.created_at)
        other_date_user = Fabricate(:user, created_at: 2.days.ago)

        expect {
          reviewable.perform(
            admin,
            :agree_and_suspend,
            reason: "Related accounts",
            suspend_until: 2.days.from_now,
            other_user_ids: [same_date_user.id, other_date_user.id],
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        expect(author.reload).to be_suspended
        expect(same_date_user.reload).to be_suspended
        expect(other_date_user.reload).to be_suspended

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged post was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => post.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
          "end_date_account_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when agree_and_suspend handles the flagged post reviewable" do
        expect {
          reviewable.perform(
            admin,
            :agree_and_suspend,
            reason: "Spam",
            suspend_until: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged post was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => post.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
          "end_date_account_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when agree_and_suspend handles a hidden flagged post reviewable" do
        post.update!(hidden: true)

        expect {
          reviewable.perform(
            admin,
            :agree_and_suspend,
            reason: "Spam",
            suspend_until: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged post was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => post.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
          "end_date_account_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when agree_and_silence handles the flagged post reviewable" do
        expect {
          reviewable.perform(
            admin,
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
            "The author of the flagged post had their ability to participate restricted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => post.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_provision" => "DECISION_PROVISION_PARTIAL_SUSPENSION",
          "end_date_service_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when agree_and_silence handles a deleted flagged post reviewable" do
        post.trash!(admin)

        expect {
          reviewable.perform(
            admin,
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
            "The author of the flagged post had their ability to participate restricted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => post.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_provision" => "DECISION_PROVISION_PARTIAL_SUSPENSION",
          "end_date_service_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when delete_user handles the flagged post reviewable" do
        content_date = reviewable.target_created_by.created_at.to_date.iso8601

        expect { reviewable.perform(admin, :delete_user) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged post had their account deleted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => content_date,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_account" => "DECISION_ACCOUNT_TERMINATED",
        )
      end

      it "records a statement when delete_user_block handles the flagged post reviewable" do
        content_date = reviewable.target_created_by.created_at.to_date.iso8601

        expect { reviewable.perform(admin, :delete_user_block) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged post had their account deleted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => content_date,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_account" => "DECISION_ACCOUNT_TERMINATED",
        )
      end

      it "records a statement when delete_and_agree_replies handles the flagged post reviewable" do
        reply =
          Fabricate(
            :post,
            topic: post.topic,
            reply_to_post_number: post.post_number,
            created_at: post.created_at,
          )
        PostReply.create!(post_id: post.id, reply_post_id: reply.id)
        post.update!(reply_count: 1)

        expect { reviewable.perform(admin, :delete_and_agree_replies) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged post was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "records a statement when delete_and_ignore_replies handles the flagged post reviewable" do
        reply =
          Fabricate(
            :post,
            topic: post.topic,
            reply_to_post_number: post.post_number,
            created_at: post.created_at,
          )
        PostReply.create!(post_id: post.id, reply_post_id: reply.id)
        post.update!(reply_count: 1)

        expect { reviewable.perform(admin, :delete_and_ignore_replies) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged post was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end
    end
  end

  describe "#perform_delete_and_agree" do
    it "notifies the user about the flagged post deletion" do
      reviewable = Fabricate(:reviewable_flagged_post)
      reviewable.add_score(
        moderator,
        PostActionType.types[:spam],
        created_at: reviewable.created_at,
      )

      reviewable.perform(moderator, :delete_and_agree)

      assert_pm_creation_enqueued(reviewable.post.user_id, "flags_agreed_and_post_deleted")
    end
  end

  describe "#perform_delete_and_agree_replies" do
    fab!(:flagged_post, :reviewable_flagged_post)
    fab!(:reply) { create_reply(flagged_post.target) }

    before { flagged_post.target.update(reply_count: 1) }

    it "ignore flagged replies" do
      flagged_reply = Fabricate(:reviewable_flagged_post, target: reply)
      flagged_post.perform(moderator, :delete_and_agree_replies)

      expect(flagged_reply.reload).to be_ignored
    end

    it "notifies users that responded to flagged post" do
      SiteSetting.notify_users_after_responses_deleted_on_flagged_post = true
      flagged_post.perform(moderator, :delete_and_agree_replies)

      expect(Jobs::SendSystemMessage.jobs.size).to eq(2)
      expect(Jobs::SendSystemMessage.jobs.last["args"].first["message_type"]).to eq(
        "flags_agreed_and_post_deleted_for_responders",
      )
    end

    it "skips responders notification when the score type doesn't match any post action flag type" do
      flagged_post.reviewable_scores.first.update!(
        reviewable_score_type: ReviewableScore.types[:needs_approval],
      )

      expect { flagged_post.perform(moderator, :delete_and_agree_replies) }.not_to change(
        Jobs::SendSystemMessage.jobs,
        :size,
      )
    end

    it "ignores flagged responses" do
      SiteSetting.notify_users_after_responses_deleted_on_flagged_post = true
      flagged_reply = Fabricate(:reviewable_flagged_post, target: reply)
      Fabricate(
        :post,
        reply_to_post_number: flagged_reply.target.post_number,
        topic: flagged_reply.target.topic,
      )
      flagged_post.perform(moderator, :delete_and_agree_replies)

      expect(flagged_reply.reload).to be_ignored
    end
  end

  describe "#perform_unsilence_user" do
    fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:flagged_post) { Fabricate(:post, user: author) }
    fab!(:reviewable) { PostActionCreator.spam(user, flagged_post).reviewable }

    let(:guardian) { Guardian.new(moderator) }

    it "is offered whenever the author is currently silenced" do
      expect(reviewable.actions_for(guardian).has?(:unsilence_user)).to eq(false)

      UserSilencer.silence(author, moderator, post_id: flagged_post.id)

      expect(reviewable.reload.actions_for(guardian).has?(:unsilence_user)).to eq(true)
    end

    it "is set apart from the actions that resolve the reviewable" do
      UserSilencer.silence(author, moderator, post_id: flagged_post.id)

      secondary_bundles = reviewable.reload.actions_for(guardian).bundles.select(&:secondary)

      expect(secondary_bundles.flat_map(&:actions).map(&:server_action)).to eq(["unsilence_user"])
    end

    it "is offered even when the silence is not linked to this post" do
      other_post = Fabricate(:post, user: author)
      UserSilencer.silence(author, moderator, post_id: other_post.id)

      expect(UserSilencer.was_silenced_for?(flagged_post)).to eq(false)
      expect(reviewable.actions_for(guardian).has?(:unsilence_user)).to eq(true)
    end

    it "lifts the silence without resolving the reviewable" do
      UserSilencer.silence(author, moderator, post_id: flagged_post.id)

      result = reviewable.perform(moderator, :unsilence_user)

      expect(author.reload.silenced?).to eq(false)
      expect(reviewable.reload).to be_pending
      expect(result.remove_reviewable_ids).to eq([])
    end

    it "attributes the unsilence to the moderator and the reviewable" do
      UserSilencer.silence(author, moderator, post_id: flagged_post.id)

      reviewable.perform(moderator, :unsilence_user)

      history =
        UserHistory.find_by(action: UserHistory.actions[:unsilence_user], target_user_id: author.id)

      expect(history.acting_user_id).to eq(moderator.id)
      expect(history.reviewable_id).to eq(reviewable.id)
    end

    it "is not offered to a moderator who cannot unsilence the author" do
      UserSilencer.silence(author, moderator, post_id: flagged_post.id)

      expect(reviewable.actions_for(Guardian.new(user)).has?(:unsilence_user)).to eq(false)
    end
  end

  describe "penalty_effect" do
    fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:flagged_post) { Fabricate(:post, user: author) }
    fab!(:reviewable) { PostActionCreator.spam(user, flagged_post).reviewable }

    let(:guardian) { Guardian.new(moderator) }

    def effect_for(action_id)
      action = reviewable.actions_for(guardian).to_a.find { |a| a.server_action == action_id.to_s }

      raise "no #{action_id} action was built" if action.nil?

      action.penalty_effect
    end

    it "is absent when the author has no penalty" do
      flagged_post.update!(hidden: true, hidden_at: Time.zone.now)

      expect(effect_for(:delete_and_agree)).to eq(nil)
      expect(effect_for(:disagree_and_restore)).to eq(nil)
    end

    it "marks actions that keep a silence that was applied for this post" do
      flagged_post.update!(hidden: true, hidden_at: Time.zone.now)
      UserSilencer.silence(author, moderator, post_id: flagged_post.id)

      expect(effect_for(:delete_and_agree)).to eq(:retains_penalty)
      expect(effect_for(:agree_and_keep_hidden)).to eq(:retains_penalty)
      expect(effect_for(:delete_and_ignore)).to eq(:retains_penalty)
      expect(effect_for(:disagree_and_restore)).to eq(:lifts_penalty)
      expect(effect_for(:unsilence_user)).to eq(:lifts_penalty)
    end

    it "does not promise a lift when the silence is not linked to this post" do
      flagged_post.update!(hidden: true, hidden_at: Time.zone.now)
      other_post = Fabricate(:post, user: author)
      UserSilencer.silence(author, moderator, post_id: other_post.id)

      expect(effect_for(:disagree_and_restore)).to eq(:retains_penalty)
      expect(effect_for(:unsilence_user)).to eq(:lifts_penalty)
    end

    it "still promises to unsilence when the author is also suspended" do
      flagged_post.update!(hidden: true, hidden_at: Time.zone.now)
      UserSilencer.silence(author, moderator, post_id: flagged_post.id)
      UserSuspender.new(
        author,
        suspended_till: 5.days.from_now,
        reason: "spam",
        by_user: moderator,
      ).suspend

      expect(effect_for(:unsilence_user)).to eq(:lifts_penalty)
      expect(effect_for(:disagree_and_restore)).to eq(:lifts_penalty)
      expect(effect_for(:delete_and_agree)).to eq(:retains_penalty)
    end

    it "does not promise a lift for a suspension" do
      flagged_post.update!(hidden: true, hidden_at: Time.zone.now)
      UserSuspender.new(
        author,
        suspended_till: 5.days.from_now,
        reason: "spam",
        by_user: moderator,
        post_id: flagged_post.id,
      ).suspend

      expect(effect_for(:disagree_and_restore)).to eq(:retains_penalty)
    end
  end

  describe "#author_penalties" do
    fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:flagged_post) { Fabricate(:post, user: author) }
    fab!(:reviewable) { PostActionCreator.spam(user, flagged_post).reviewable }

    it "is empty when the author has no penalty" do
      expect(reviewable.author_penalties).to eq([])
    end

    it "describes a silence applied for this post" do
      UserSilencer.silence(author, moderator, post_id: flagged_post.id, reason: "spammy")

      penalty = reviewable.author_penalties.sole

      expect(penalty.kind).to eq(:silence)
      expect(penalty.from_this_target).to eq(true)
      expect(penalty.applied_by).to eq(moderator)
      expect(penalty.automatic).to eq(false)
      expect(penalty.reason).to include("spammy")
      expect(penalty.applied_at).to be_present
    end

    it "marks a penalty applied by a bot as automatic" do
      UserSilencer.silence(author, Discourse.system_user, post_id: flagged_post.id)

      expect(reviewable.author_penalties.sole.automatic).to eq(true)
    end

    it "reports a silence that was not applied for this post" do
      other_post = Fabricate(:post, user: author)
      UserSilencer.silence(author, moderator, post_id: other_post.id)

      expect(reviewable.author_penalties.sole.from_this_target).to eq(false)
    end

    it "reports both a silence and a suspension" do
      UserSilencer.silence(author, moderator, post_id: flagged_post.id)
      UserSuspender.new(
        author,
        suspended_till: 5.days.from_now,
        reason: "spam",
        by_user: moderator,
      ).suspend

      expect(reviewable.author_penalties.map(&:kind)).to contain_exactly(:silence, :suspension)
    end
  end

  describe "#perform_unsilence_user_and_ignore" do
    it "unsilences the user and resolves the reviewable without restoring the deleted post" do
      reviewable = Fabricate(:reviewable_flagged_post)
      flagged_post = reviewable.post
      target_user = flagged_post.user
      flagged_post.update!(hidden: true, user_deleted: true)
      UserSilencer.silence(target_user, moderator, post_id: flagged_post.id)

      reviewable.perform(moderator, :unsilence_user_and_ignore)

      expect(target_user.reload.silenced?).to eq(false)
      expect(flagged_post.reload.user_deleted?).to eq(true)
      expect(reviewable.reload).to be_ignored
    end
  end

  describe "#perform_disagree" do
    it "restores a hidden post even when the author would no longer pass post validations" do
      SiteSetting.newuser_max_embedded_media = 1

      author = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
      flagged_post =
        create_post(
          user: author,
          raw: "![one](http://example.com/one.png)\n![two](http://example.com/two.png)",
        )
      reviewable = PostActionCreator.spam(user, flagged_post).reviewable
      flagged_post.hide!(PostActionType.types[:spam])

      author.update!(trust_level: TrustLevel[0])

      expect { reviewable.perform(moderator, :disagree) }.not_to raise_error
      expect(flagged_post.reload.hidden).to eq(false)
      expect(flagged_post.topic.reload.visible).to eq(true)
    end
  end

  describe "#perform_disagree_and_restore" do
    it "notifies the user about the flagged post being restored" do
      reviewable = Fabricate(:reviewable_flagged_post)
      reviewable.post.update(
        hidden: true,
        hidden_at: Time.zone.now,
        hidden_reason_id: PostActionType.types[:spam],
      )

      reviewable.perform(moderator, :disagree_and_restore)

      assert_pm_creation_enqueued(reviewable.post.user_id, "flags_disagreed")
    end

    it "unsilences the user if they were silenced for the post" do
      reviewable = Fabricate(:reviewable_flagged_post)
      target_user = reviewable.post.user
      reviewable.post.update(
        hidden: true,
        hidden_at: Time.zone.now,
        hidden_reason_id: PostActionType.types[:spam],
      )
      UserSilencer.silence(target_user, moderator, post_id: reviewable.post.id)

      expect(target_user.reload.silenced?).to eq(true)

      reviewable.perform(moderator, :disagree_and_restore)

      expect(target_user.reload.silenced?).to eq(false)
    end

    it "attributes the unsilence to the moderator and the reviewable" do
      reviewable = Fabricate(:reviewable_flagged_post)
      target_user = reviewable.post.user
      reviewable.post.update(
        hidden: true,
        hidden_at: Time.zone.now,
        hidden_reason_id: PostActionType.types[:spam],
      )
      UserSilencer.silence(target_user, moderator, post_id: reviewable.post.id)

      reviewable.perform(moderator, :disagree_and_restore)

      history =
        UserHistory.find_by(
          action: UserHistory.actions[:unsilence_user],
          target_user_id: target_user.id,
        )

      expect(history.acting_user_id).to eq(moderator.id)
      expect(history.reviewable_id).to eq(reviewable.id)
    end

    context "with category group moderator" do
      fab!(:group)
      fab!(:category_moderator) { Fabricate(:user, refresh_auto_groups: true) }

      before do
        SiteSetting.enable_category_group_moderation = true
        group.add(category_moderator)
      end

      it "unsilences the user if they were silenced for a post in the moderated category" do
        category = Fabricate(:category)
        Fabricate(:category_moderation_group, category: category, group: group)

        topic = Fabricate(:topic, category: category)
        post = Fabricate(:post, topic: topic)
        target_user = post.user

        reviewable = PostActionCreator.spam(user, post).reviewable
        post.update(hidden: true, hidden_at: Time.zone.now)
        UserSilencer.silence(target_user, moderator, post_id: post.id)

        expect(target_user.reload.silenced?).to eq(true)

        reviewable.perform(category_moderator, :disagree_and_restore)

        expect(post.reload.hidden?).to eq(false)
        expect(target_user.reload.silenced?).to eq(false)
      end
    end
  end

  describe "recalculating the reviewable score" do
    let(:expected_score) { 8 }
    let(:reviewable) { Fabricate(:reviewable_flagged_post, score: expected_score) }

    it "doesn't recalculate the score after ignore" do
      reviewable.perform(moderator, :ignore_and_do_nothing)

      expect(reviewable.score).to eq(expected_score)
    end

    it "doesn't recalculate the score after disagree" do
      reviewable.perform(moderator, :disagree)

      expect(reviewable.score).to eq(expected_score)
    end
  end

  def assert_pm_creation_enqueued(user_id, pm_type)
    expect(Jobs::SendSystemMessage.jobs.length).to eq(1)
    job = Jobs::SendSystemMessage.jobs[0]
    expect(job["args"][0]["user_id"]).to eq(user_id)
    expect(job["args"][0]["message_type"]).to eq(pm_type)
  end

  def create_reply(post)
    PostCreator.create(
      Fabricate(:user),
      raw: "this is the reply text",
      reply_to_post_number: post.post_number,
      topic_id: post.topic,
    )
  end
end
