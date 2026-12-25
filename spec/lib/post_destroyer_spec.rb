# frozen_string_literal: true

RSpec.describe PostDestroyer do
  before { UserActionManager.enable }

  fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
  fab!(:admin)
  fab!(:coding_horror) { Fabricate(:coding_horror, refresh_auto_groups: true) }
  let(:post) { create_post }

  describe "destroy_old_hidden_posts" do
    it "destroys posts that have been hidden for 30 days" do
      now = Time.now

      freeze_time(now - 60.days)
      topic = post.topic
      reply1 = create_post(topic: topic)

      freeze_time(now - 40.days)
      reply2 = create_post(topic: topic)
      reply2.hide!(PostActionType.types[:off_topic])

      freeze_time(now - 20.days)
      reply3 = create_post(topic: topic)
      reply3.hide!(PostActionType.types[:off_topic])

      freeze_time(now - 10.days)
      reply4 = create_post(topic: topic)

      freeze_time(now)
      PostDestroyer.destroy_old_hidden_posts

      reply1.reload
      reply2.reload
      reply3.reload
      reply4.reload

      expect(reply1.deleted_at).to eq(nil)
      expect(reply2.deleted_at).not_to eq(nil)
      expect(reply3.deleted_at).to eq(nil)
      expect(reply4.deleted_at).to eq(nil)
    end
  end

  describe "destroy_old_stubs" do
    it "destroys stubs for deleted by user topics" do
      SiteSetting.delete_removed_posts_after = 24

      PostDestroyer.new(post.user, post).destroy
      post.update_column(:updated_at, 2.days.ago)

      PostDestroyer.destroy_stubs
      expect(post.reload.deleted_at).not_to eq(nil)
    end

    it "destroys stubs for deleted by user posts" do
      SiteSetting.delete_removed_posts_after = 24
      topic = post.topic
      reply1 = create_post(topic: topic)
      reply2 = create_post(topic: topic)
      reply3 = create_post(topic: topic)

      PostDestroyer.new(reply1.user, reply1).destroy
      PostDestroyer.new(reply2.user, reply2).destroy

      reply2.update_column(:updated_at, 2.days.ago)

      PostDestroyer.destroy_stubs

      reply1.reload
      reply2.reload
      reply3.reload

      expect(reply1.deleted_at).to eq(nil)
      expect(reply2.deleted_at).not_to eq(nil)
      expect(reply3.deleted_at).to eq(nil)

      # if topic is deleted we should still be able to destroy stubs

      topic.trash!
      reply1.update_column(:updated_at, 2.days.ago)
      PostDestroyer.destroy_stubs

      reply1.reload
      expect(reply1.deleted_at).to eq(nil)

      # flag the post, it should not nuke the stub anymore
      topic.recover!
      reviewable = PostActionCreator.spam(coding_horror, reply1).reviewable

      PostDestroyer.destroy_stubs

      reply1.reload
      expect(reply1.deleted_at).to eq(nil)

      # ignore the flag, we should be able to delete the stub
      reviewable.perform(Discourse.system_user, :ignore_and_do_nothing)
      PostDestroyer.destroy_stubs

      reply1.reload
      expect(reply1.deleted_at).to_not eq(nil)
    end

    it "uses the delete_removed_posts_after site setting" do
      topic = post.topic
      reply1 = create_post(topic: topic)
      reply2 = create_post(topic: topic)

      PostDestroyer.new(reply1.user, reply1).destroy
      PostDestroyer.new(reply2.user, reply2).destroy

      SiteSetting.delete_removed_posts_after = 1

      reply2.update_column(:updated_at, 70.minutes.ago)

      PostDestroyer.destroy_stubs

      reply1.reload
      reply2.reload

      expect(reply1.deleted_at).to eq(nil)
      expect(reply2.deleted_at).not_to eq(nil)

      SiteSetting.delete_removed_posts_after = 72

      reply1.update_column(:updated_at, 2.days.ago)

      PostDestroyer.destroy_stubs

      expect(reply1.reload.deleted_at).to eq(nil)

      SiteSetting.delete_removed_posts_after = 47

      PostDestroyer.destroy_stubs

      expect(reply1.reload.deleted_at).not_to eq(nil)
    end

    it "deletes posts immediately if delete_removed_posts_after is 0" do
      topic = post.topic
      reply1 = create_post(topic: topic)

      SiteSetting.delete_removed_posts_after = 0

      PostDestroyer.new(reply1.user, reply1).destroy

      expect(reply1.reload.deleted_at).not_to eq(nil)
    end
  end

  describe "recovery and user actions" do
    it "recreates user actions" do
      reply = create_post(topic: post.topic)
      author = reply.user

      post_action =
        author.user_actions.where(action_type: UserAction::REPLY, target_post_id: reply.id).first
      expect(post_action).to be_present

      PostDestroyer.new(moderator, reply).destroy

      # User Action is removed
      post_action =
        author.user_actions.where(action_type: UserAction::REPLY, target_post_id: reply.id).first
      expect(post_action).to be_blank

      PostDestroyer.new(moderator, reply).recover

      # On recovery, the user action is recreated
      post_action =
        author.user_actions.where(action_type: UserAction::REPLY, target_post_id: reply.id).first
      expect(post_action).to be_present
    end

    it "creates a staff log entry when recovering the first post" do
      first_post = create_post
      PostDestroyer.new(moderator, first_post).destroy

      expect { PostDestroyer.new(moderator, first_post).recover }.to change {
        UserHistory.where(action: UserHistory.actions[:recover_topic]).count
      }.by(1)
    end

    it "creates a staff log entry when recovering a reply" do
      reply = create_post(topic: post.topic)

      PostDestroyer.new(moderator, reply).destroy

      expect { PostDestroyer.new(moderator, reply).recover }.to change {
        UserHistory.where(action: UserHistory.actions[:recover_post]).count
      }.by(1)
    end

    it "works with topics and posts with no user" do
      post = Fabricate(:post)
      UserDestroyer.new(Discourse.system_user).destroy(post.user, delete_posts: true)

      expect { PostDestroyer.new(admin, post.reload).recover }.to change { post.reload.user_id }.to(
        Discourse.system_user.id,
      ).and change { post.topic.user_id }.to(Discourse.system_user.id)
    end

    it "bypassed validation when updating users" do
      post = create_post

      # ensure user would fail validations
      UserEmail.where(user_id: post.user_id).delete_all

      PostDestroyer.new(admin, post.reload).destroy
      PostDestroyer.new(admin, post.reload, force_destroy: true).destroy

      expect(Post.with_deleted.find_by(id: post.id)).to eq(nil)
    end

    describe "post_count recovery" do
      before do
        post
        @user = post.user
        @reply = create_post(topic: post.topic, user: @user)
        expect(@user.user_stat.post_count).to eq(1)
      end

      it "Recovers the post correctly" do
        PostDestroyer.new(admin, post).destroy

        post.reload
        PostDestroyer.new(admin, post).recover
        recovered_topic = post.reload.topic

        expect(recovered_topic.deleted_at).to be_nil
        expect(recovered_topic.deleted_by_id).to be_nil
      end

      context "with recover" do
        it "doesn't raise an error when the raw doesn't change" do
          PostRevisor.new(@reply).revise!(
            @user,
            { edit_reason: "made a change" },
            force_new_version: true,
          )
          PostDestroyer.new(@user, @reply.reload).recover
        end

        it "restores media whose addition would need review" do
          media_reply = create_post(topic: post.topic, user: @user, raw: "hello world ![](/a.png)")
          SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_4]
          PostDestroyer.new(@user, media_reply).destroy

          PostDestroyer.new(@user, media_reply.reload).recover

          expect(media_reply.reload.raw).to eq("hello world ![](/a.png)")
        end

        it "does not recover a post that was not deleted by its author" do
          PostRevisor.new(@reply).revise!(
            admin,
            { raw: "this is a change to the post" },
            force_new_version: true,
          )
          PostDestroyer.new(@user, @reply.reload).recover
          expect(@reply.reload.raw).to eq("this is a change to the post")
        end

        it "increments the user's post count" do
          PostDestroyer.new(@user, @reply).destroy
          expect(@user.user_stat.topic_count).to eq(1)
          expect(@user.user_stat.post_count).to eq(1)

          PostDestroyer.new(@user, @reply.reload).recover
          expect(@user.user_stat.topic_count).to eq(1)
          expect(@user.reload.user_stat.post_count).to eq(1)

          expect(
            UserAction.where(
              target_topic_id: post.topic_id,
              action_type: UserAction::NEW_TOPIC,
            ).count,
          ).to eq(1)
          expect(
            UserAction.where(target_topic_id: post.topic_id, action_type: UserAction::REPLY).count,
          ).to eq(1)
        end

        it "runs the SyncTopicUserBookmarked for the topic that the post is in so topic_users.bookmarked is correct" do
          PostDestroyer.new(@user, @reply).destroy
          expect_enqueued_with(
            job: :sync_topic_user_bookmarked,
            args: {
              topic_id: @reply.topic_id,
            },
          ) { PostDestroyer.new(@user, @reply.reload).recover }
        end
      end

      context "when recovered by admin" do
        it "sets user_deleted to false" do
          PostDestroyer.new(@user, @reply).destroy
          expect(@reply.reload.user_deleted).to eq(true)

          PostDestroyer.new(admin, @reply).recover
          expect(@reply.reload.user_deleted).to eq(false)
        end

        it "increments the user's post count" do
          PostDestroyer.new(moderator, @reply).destroy
          expect(@user.reload.user_stat.topic_count).to eq(1)
          expect(@user.user_stat.post_count).to eq(0)

          PostDestroyer.new(admin, @reply).recover
          expect(@user.reload.user_stat.topic_count).to eq(1)
          expect(@user.user_stat.post_count).to eq(1)

          PostDestroyer.new(moderator, post).destroy
          expect(@user.reload.user_stat.topic_count).to eq(0)
          expect(@user.user_stat.post_count).to eq(0)

          PostDestroyer.new(admin, post).recover
          expect(@user.reload.user_stat.topic_count).to eq(1)
          expect(@user.user_stat.post_count).to eq(1)

          expect(
            UserAction.where(
              target_topic_id: post.topic_id,
              action_type: UserAction::NEW_TOPIC,
            ).count,
          ).to eq(1)
          expect(
            UserAction.where(target_topic_id: post.topic_id, action_type: UserAction::REPLY).count,
          ).to eq(1)
        end

        context "when recovered by user with access to moderate topic category" do
          fab!(:review_user, :user)

          before do
            SiteSetting.enable_category_group_moderation = true
            review_group = Fabricate(:group)
            review_category = Fabricate(:category)
            Fabricate(:category_moderation_group, category: review_category, group: review_group)
            @reply.topic.update!(category: review_category)
            review_group.users << review_user
          end

          context "when the post has a Reviewable record" do
            before do
              ReviewableFlaggedPost.needs_review!(target: @reply, created_by: Fabricate(:user))
            end

            def changes_deleted_at_to_nil
              PostDestroyer.new(Discourse.system_user, @reply, context: "Automated testing").destroy
              @reply.reload
              expect(@reply.user_deleted).to eq(false)
              expect(@reply.deleted_at).not_to eq(nil)

              PostDestroyer.new(review_user, @reply).recover
              @reply.reload
              expect(@reply.deleted_at).to eq(nil)
            end

            it "changes deleted_at to nil" do
              changes_deleted_at_to_nil
            end

            context "when the topic is deleted" do
              before { @reply.topic.trash! }

              it "changes deleted_at to nil" do
                changes_deleted_at_to_nil
              end
            end
          end
        end
      end
    end
  end

  describe "recovery and post actions" do
    fab!(:codinghorror) { coding_horror }
    let!(:like) { PostActionCreator.like(codinghorror, post).post_action }
    let!(:another_like) { PostActionCreator.like(moderator, post).post_action }

    it "restores public post actions" do
      PostDestroyer.new(moderator, post).destroy
      expect(PostAction.exists?(id: like.id)).to eq(false)

      PostDestroyer.new(moderator, post).recover
      expect(PostAction.exists?(id: like.id)).to eq(true)
    end

    it "does not recover previously-deleted actions" do
      PostActionDestroyer.destroy(codinghorror, post, :like)
      expect(PostAction.exists?(id: like.id)).to eq(false)

      PostDestroyer.new(moderator, post).destroy
      PostDestroyer.new(moderator, post).recover
      expect(PostAction.exists?(id: another_like.id)).to eq(true)
      expect(PostAction.exists?(id: like.id)).to eq(false)
    end

    it "updates post like count" do
      PostDestroyer.new(moderator, post).destroy
      PostDestroyer.new(moderator, post).recover
      post.reload
      expect(post.like_count).to eq(2)
      expect(post.custom_fields["deleted_public_actions"]).to be_nil
    end

    it "restores PostReply when the reply is recovered" do
      reply =
        create_post(topic: post.topic, user: codinghorror, reply_to_post_number: post.post_number)
      expect(post.post_replies.count).to eq(1)

      PostDestroyer.new(moderator, reply).destroy
      expect(post.post_replies.count).to eq(0)

      PostDestroyer.new(moderator, reply.reload).recover
      expect(post.post_replies.reload.count).to eq(1)
    end

    it "restores reply_count when the reply is recovered" do
      reply =
        create_post(topic: post.topic, user: codinghorror, reply_to_post_number: post.post_number)
      expect(post.reload.reply_count).to eq(1)

      PostDestroyer.new(moderator, reply).destroy
      expect(post.reload.reply_count).to eq(0)

      PostDestroyer.new(moderator, reply.reload).recover
      expect(post.reload.reply_count).to eq(1)
    end

    it "restores PostReply for quoted posts when recovered" do
      reply =
        create_post(
          topic: post.topic,
          user: codinghorror,
          raw:
            "[quote=\"#{post.user.username}, post:#{post.post_number}, topic:#{post.topic_id}\"]\nquoted\n[/quote]\nmy reply",
        )
      expect(post.post_replies.count).to eq(1)
      expect(reply.reply_to_post_number).to be_nil

      PostDestroyer.new(moderator, reply).destroy
      expect(post.post_replies.count).to eq(0)

      PostDestroyer.new(moderator, reply.reload).recover
      expect(post.post_replies.reload.count).to eq(1)
    end
  end

  describe "basic destroying" do
    it "as the creator of the post, doesn't delete the post" do
      post2 = create_post
      user_stat = post2.user.user_stat

      called = 0
      topic_destroyed = ->(topic, user) do
        expect(topic).to eq(post2.topic)
        expect(user).to eq(post2.user)
        called += 1
      end

      DiscourseEvent.on(:topic_destroyed, &topic_destroyed)

      @orig = post2.cooked
      # Guardian.new(post2.user).can_delete_post?(post2) == false
      PostDestroyer.new(post2.user, post2).destroy
      post2.reload

      expect(post2.deleted_at).to be_blank
      expect(post2.deleted_by).to be_blank
      expect(post2.user_deleted).to eq(true)
      expect(post2.raw).to eq(I18n.t("js.topic.deleted_by_author_simple"))
      expect(post2.version).to eq(2)
      expect(called).to eq(1)
      expect(user_stat.reload.post_count).to eq(0)
      expect(user_stat.reload.topic_count).to eq(1)

      called = 0
      topic_recovered = ->(topic, user) do
        expect(topic).to eq(post2.topic)
        expect(user).to eq(post2.user)
        called += 1
      end

      DiscourseEvent.on(:topic_recovered, &topic_recovered)

      # lets try to recover
      PostDestroyer.new(post2.user, post2).recover
      post2.reload
      expect(post2.version).to eq(3)
      expect(post2.user_deleted).to eq(false)
      expect(post2.cooked).to eq(@orig)
      expect(called).to eq(1)
      expect(user_stat.reload.post_count).to eq(0)
      expect(user_stat.reload.topic_count).to eq(1)
    ensure
      DiscourseEvent.off(:topic_destroyed, &topic_destroyed)
      DiscourseEvent.off(:topic_recovered, &topic_recovered)
    end

    it "blanks and restores the post when the author deletes and undeletes it in a slow mode topic" do
      reply = create_post(topic: post.topic)
      original_raw = reply.raw
      reply.topic.update!(slow_mode_seconds: 1.hour.to_i)
      freeze_time 1.hour.from_now

      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.raw).to eq(I18n.t("js.post.deleted_by_author_simple"))

      freeze_time 1.hour.from_now
      PostDestroyer.new(reply.user, reply).recover

      expect(reply.reload.raw).to eq(original_raw)
    end

    it "keeps a moderator's edit when the author undeletes a post without a deletion revision" do
      reply = create_post(topic: post.topic)
      reply.revise(moderator, { raw: "This post was cleaned up by a moderator" })
      reply.update_column(:user_deleted, true)

      PostDestroyer.new(reply.user, reply).recover

      expect(reply.reload.raw).to eq("This post was cleaned up by a moderator")
    end

    it "maintains history when a user destroys a hidden post" do
      post.hide!(PostActionType.types[:inappropriate])
      PostDestroyer.new(post.user, post).destroy
      expect(post.revisions[0].modifications["raw"]).to be_present
    end

    it "keeps a post hidden by flags hidden and flagged when the author deletes and undeletes it" do
      flag = PostActionCreator.spam(coding_horror, post).post_action
      post.hide!(PostActionType.types[:spam])

      PostDestroyer.new(post.user, post).destroy
      PostDestroyer.new(post.user, post).recover

      expect(post.reload).to be_hidden
      expect(post.flags).to contain_exactly(flag)
      expect(post.topic).not_to be_visible
    end

    it "resolves reviewable when author deletes their flagged post and undeletes" do
      reply = create_post(topic: post.topic)
      result = PostActionCreator.spam(coding_horror, reply)
      PostActionCreator.inappropriate(Fabricate(:user, refresh_auto_groups: true), reply)
      reviewable = result.reviewable

      expect(reviewable).to be_pending

      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.user_deleted).to eq(true)
      expect(reviewable.reload).to be_ignored
      expect(reviewable.reviewable_scores.first.reviewed_by_id).to eq(Discourse.system_user.id)
      expect(reviewable.reviewable_scores.first.reviewed_at).to be_present

      history = reviewable.reviewable_histories.last
      expect(history.reviewable_history_type).to eq("transitioned")
      expect(history.created_by).to eq(Discourse.system_user)

      PostDestroyer.new(reply.user, reply).recover
      expect(reply.reload.user_deleted).to eq(false)
      expect(reviewable.reload).to be_pending
      expect(reviewable.reviewable_scores).to all(
        have_attributes(status: "pending", reviewed_by_id: nil, reviewed_at: nil),
      )
      expect(reviewable.reviewable_notes.pluck(:user_id, :content)).to eq(
        [[Discourse.system_user.id, I18n.t("reviewables.post_restored_by_author")]],
      )

      history = reviewable.reviewable_histories.last
      expect(history.reviewable_history_type).to eq("transitioned")
      expect(history.created_by).to eq(Discourse.system_user)
    end

    it "resolves reviewables whose type is no longer defined when the author deletes their post" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable
      reviewable.update_columns(type: "ReviewableDoesntExist", type_source: "some-plugin")

      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.user_deleted).to eq(true)

      reviewable = Reviewable.find(reviewable.id)
      expect(reviewable).to be_a(Reviewable::UnknownType)
      expect(reviewable).to be_ignored
      expect(reviewable.type_source).to eq("some-plugin")
      expect(reviewable.reviewable_scores.first.reviewed_by_id).to eq(Discourse.system_user.id)
      expect(reviewable.reviewable_histories.last.reviewable_history_type).to eq("transitioned")
    end

    it "does not restore reviewable when manually ignored by moderator" do
      reply = create_post(topic: post.topic)
      result = PostActionCreator.spam(coding_horror, reply)
      reviewable = result.reviewable

      expect(reviewable).to be_present
      expect(reviewable).to be_pending

      reviewable.perform(moderator, :ignore_and_do_nothing)

      expect(reviewable.reload).to be_ignored
      expect(reviewable.reviewable_scores.first.reviewed_by_id).to eq(moderator.id)

      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.user_deleted).to eq(true)

      PostDestroyer.new(reply.user, reply).recover

      expect(reply.reload.user_deleted).to eq(false)
      expect(reviewable.reload).to be_ignored
    end

    it "restores the flags when a moderator edits the post after the author deletes it" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable
      PostDestroyer.new(reply.user, reply).destroy
      freeze_time 1.hour.from_now
      reply.revise(moderator, { raw: "This post was cleaned up by a moderator" })

      PostDestroyer.new(reply.user, reply.reload).recover

      expect(reviewable.reload).to be_pending
      expect(reply.raw).to eq("This post was cleaned up by a moderator")
    end

    it "keeps a reviewable the system ignored before the deletion ignored when the author undeletes" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable
      reviewable.perform(Discourse.system_user, :ignore_and_do_nothing)

      freeze_time 1.hour.from_now
      PostDestroyer.new(reply.user, reply).destroy
      PostDestroyer.new(reply.user, reply).recover

      expect(reviewable.reload).to be_ignored
    end

    it "restores a reviewable when the author undeletes a post without revisions" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable
      PostDestroyer.new(reply.user, reply).destroy
      reply.revisions.destroy_all

      PostDestroyer.new(reply.user, reply).recover

      expect(reviewable.reload).to be_pending
      expect(reviewable.reviewable_scores).to all(be_pending)
    end

    it "resolves reviewable when author deletes their post via perform_delete (delete_removed_posts_after = 0)" do
      SiteSetting.delete_removed_posts_after = 0

      reply = create_post(topic: post.topic)
      reviewable =
        ReviewablePost.needs_review!(
          target: reply,
          created_by: Discourse.system_user,
          reviewable_by_moderator: true,
        )

      expect(reviewable).to be_pending

      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(reviewable.reload).to be_ignored
    end

    it "ignores all pending reviewables when the author immediately deletes an unpenalized post" do
      SiteSetting.delete_removed_posts_after = 0
      reply = create_post(topic: post.topic)
      flagged_reviewable = PostActionCreator.spam(coding_horror, reply).reviewable
      post_reviewable = ReviewablePost.queue_for_review(reply)

      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload).to be_trashed
      [flagged_reviewable, post_reviewable].each do |reviewable|
        expect(reviewable.reload).to be_ignored
        expect(reviewable.reviewable_scores).to all(
          have_attributes(status: "ignored", reviewed_by_id: Discourse.system_user.id),
        )
      end
    end

    it "keeps all pending reviewables when a silenced author immediately deletes the post" do
      SiteSetting.delete_removed_posts_after = 0
      reply = create_post(topic: post.topic)
      flagged_reviewable = PostActionCreator.spam(coding_horror, reply).reviewable
      post_reviewable = ReviewablePost.queue_for_review(reply)
      UserSilencer.silence(reply.user, moderator, post_id: reply.id)

      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload).to be_trashed
      [flagged_reviewable, post_reviewable].each do |reviewable|
        expect(reviewable.reload).to be_pending
        expect(reviewable.reviewable_scores).to all(be_pending)
        expect(reviewable.reviewable_notes.last).to have_attributes(
          user: Discourse.system_user,
          content: I18n.t("reviewables.post_deleted_by_author_after_penalty"),
        )
      end
    end

    it "does not auto-ignore reviewable when author was silenced for the post" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      UserSilencer.silence(reply.user, moderator, post_id: reply.id)
      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.user_deleted).to eq(true)
      expect(reviewable.reload).to be_pending
      expect(reviewable.reviewable_notes.last.content).to eq(
        I18n.t("reviewables.post_deleted_by_author_after_penalty"),
      )

      PostDestroyer.new(reply.user, reply).recover

      expect(reply.reload.user_deleted).to eq(false)
      expect(reviewable.reload).to be_pending
    end

    it "does not auto-ignore reviewable when author was suspended for the post" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      UserSuspender.new(
        reply.user,
        suspended_till: 5.days.from_now,
        reason: "spam",
        by_user: moderator,
        post_id: reply.id,
      ).suspend
      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.user_deleted).to eq(true)
      expect(reviewable.reload).to be_pending

      PostDestroyer.new(reply.user, reply).recover

      expect(reply.reload.user_deleted).to eq(false)
      expect(reviewable.reload).to be_pending
    end

    it "auto-ignores reviewable when author was silenced but is no longer silenced" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      UserSilencer.silence(reply.user, moderator, post_id: reply.id)
      UserSilencer.unsilence(reply.user, moderator)
      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.user_deleted).to eq(true)
      expect(reviewable.reload).to be_ignored
    end

    it "auto-ignores reviewable when author was suspended but is no longer suspended" do
      reply = create_post(topic: post.topic)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      UserSuspender.new(
        reply.user,
        suspended_till: 5.days.from_now,
        reason: "spam",
        by_user: moderator,
        post_id: reply.id,
      ).suspend
      reply.user.update!(suspended_till: nil, suspended_at: nil)
      PostDestroyer.new(reply.user, reply).destroy

      expect(reply.reload.user_deleted).to eq(true)
      expect(reviewable.reload).to be_ignored
    end

    it "when topic is destroyed, it updates user_stats correctly" do
      SiteSetting.min_topic_title_length = 5
      post.topic.update_column(:title, "xyz")

      user1 = post.user
      user2 = Fabricate(:user)
      reply = create_post(topic_id: post.topic_id, user: user2)
      reply2 = create_post(topic_id: post.topic_id, user: user1)
      expect(user1.user_stat.topic_count).to eq(1)
      expect(user1.user_stat.post_count).to eq(1)
      expect(user2.user_stat.topic_count).to eq(0)
      expect(user2.user_stat.post_count).to eq(1)

      PostDestroyer.new(admin, post).destroy
      user1.reload
      user2.reload
      expect(user1.user_stat.topic_count).to eq(0)
      expect(user1.user_stat.post_count).to eq(0)
      expect(user2.user_stat.topic_count).to eq(0)
      expect(user2.user_stat.post_count).to eq(0)
    end

    it "does not update post_count or topic_count to a negative number" do
      user1 = post.user
      reply2 = create_post(topic_id: post.topic_id, user: user1)
      expect(user1.user_stat.topic_count).to eq(1)
      expect(user1.user_stat.post_count).to eq(1)

      user1.user_stat.update!(topic_count: 0)
      user1.user_stat.update!(post_count: 0)

      PostDestroyer.new(admin, post).destroy
      user1.reload
      expect(user1.user_stat.topic_count).to eq(0)
      expect(user1.user_stat.post_count).to eq(0)
    end

    it "deletes the published page associated with the topic" do
      slug = "my-published-page"
      publish_result = PublishedPage.publish!(admin, post.topic, slug)
      pp = publish_result.last
      expect(publish_result.first).to eq(true)

      PostDestroyer.new(admin, post).destroy

      expect(PublishedPage.find_by(id: pp.id)).to be_nil
    end

    it "accepts a delete_removed_posts_after option" do
      SiteSetting.delete_removed_posts_after = 0

      post.update!(post_number: 2)

      PostDestroyer.new(post.user, post, delete_removed_posts_after: 1).destroy

      post.reload

      expect(post.deleted_at).to eq(nil)
      expect(post.user_deleted).to eq(true)

      expect(post.raw).to eq(I18n.t("js.post.deleted_by_author_simple"))
    end

    it "runs the SyncTopicUserBookmarked for the topic that the post is in so topic_users.bookmarked is correct" do
      post2 = create_post
      PostDestroyer.new(post2.user, post2).destroy
      expect_job_enqueued(job: :sync_topic_user_bookmarked, args: { topic_id: post2.topic_id })
    end

    it "skips post revise validations when post is marked for deletion by the author" do
      SiteSetting.min_first_post_length = 100
      post =
        create_post(
          raw: "this is a long post what passes the min_first_post_length validation " * 3,
        )
      PostDestroyer.new(post.user, post).destroy
      post.reload
      expect(post.errors).to be_blank
      expect(post.revisions.count).to eq(1)
      expect(post.raw).to eq(I18n.t("js.topic.deleted_by_author_simple"))
      expect(post.user_deleted).to eq(true)
      expect(post.topic.closed).to eq(true)
    end

    it "reopens only the topic closed by the author deletion when the author undeletes it" do
      PostDestroyer.new(post.user, post).destroy
      PostDestroyer.new(post.user, post.reload).recover

      expect(post.topic.reload).to be_open

      post.topic.update_status("closed", true, moderator)

      PostDestroyer.new(post.user, post.reload).destroy
      PostDestroyer.new(post.user, post.reload).recover

      expect(post.topic.reload).to be_closed
    end

    context "as a moderator" do
      it "deletes the post" do
        author = post.user
        reply = create_post(topic_id: post.topic_id, user: author)

        post_count = author.post_count
        history_count = UserHistory.count

        PostDestroyer.new(moderator, reply).destroy

        expect(reply.deleted_at).to be_present
        expect(reply.deleted_by).to eq(moderator)

        author.reload
        expect(author.post_count).to eq(post_count - 1)
        expect(UserHistory.count).to eq(history_count + 1)
      end

      it "links the staff action log to the reviewable when passed via opts" do
        reply = create_post(topic_id: post.topic_id, user: post.user)
        reviewable = Fabricate(:reviewable_flagged_post, target: reply)

        expect {
          PostDestroyer.new(moderator, reply, reviewable_id: reviewable.id).destroy
        }.to change {
          UserHistory.where(
            action: UserHistory.actions[:delete_post],
            reviewable_id: reviewable.id,
          ).count
        }.by(1)
      end
    end

    context "when deleted by user with access to moderate topic category" do
      fab!(:review_user, :user)

      before do
        SiteSetting.enable_category_group_moderation = true
        review_group = Fabricate(:group)
        review_category = Fabricate(:category)
        Fabricate(:category_moderation_group, category: review_category, group: review_group)
        post.topic.update!(category: review_category)
        review_group.users << review_user
      end

      context "when the post has a reviewable" do
        it "deletes the post" do
          author = post.user
          reply = create_post(topic_id: post.topic_id, user: author)
          ReviewableFlaggedPost.needs_review!(target: reply, created_by: Fabricate(:user))

          post_count = author.post_count
          history_count = UserHistory.count

          PostDestroyer.new(review_user, reply).destroy

          expect(reply.deleted_at).to be_present
          expect(reply.deleted_by).to eq(review_user)

          author.reload
          expect(author.post_count).to eq(post_count - 1)
          expect(UserHistory.count).to eq(history_count + 1)
        end
      end
    end

    context "as an admin" do
      it "deletes the post" do
        PostDestroyer.new(admin, post).destroy
        expect(post.deleted_at).to be_present
        expect(post.deleted_by).to eq(admin)
      end

      it "updates the user's topic_count for first post" do
        author = post.user
        expect {
          PostDestroyer.new(admin, post).destroy
          author.reload
        }.to change { author.topic_count }.by(-1)
        expect(author.user_stat.post_count).to eq(0)
      end

      it "updates the user's post_count for reply" do
        author = post.user
        reply = create_post(topic: post.topic, user: author)
        expect {
          PostDestroyer.new(admin, reply).destroy
          author.reload
        }.to change { author.post_count }.by(-1)
        expect(author.user_stat.topic_count).to eq(1)
      end

      it "doesn't count whispers" do
        user_stat = admin.user_stat
        whisper =
          PostCreator.new(
            admin,
            topic_id: post.topic.id,
            reply_to_post_number: 1,
            post_type: Post.types[:whisper],
            raw: "this is a whispered reply",
          ).create
        expect(user_stat.reload.post_count).to eq(0)
        expect { PostDestroyer.new(admin, whisper).destroy }.to_not change {
          user_stat.reload.post_count
        }
      end
    end
  end
end
