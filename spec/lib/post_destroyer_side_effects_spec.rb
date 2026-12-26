# frozen_string_literal: true

RSpec.describe PostDestroyer do
  before { UserActionManager.enable }

  fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
  fab!(:admin)
  fab!(:coding_horror) { Fabricate(:coding_horror, refresh_auto_groups: true) }
  let(:post) { create_post }

  describe "private message" do
    fab!(:author, :user)
    fab!(:private_message) { Fabricate(:private_message_topic, user: author) }
    fab!(:first_post) { Fabricate(:post, topic: private_message, user: author) }
    fab!(:second_post) { Fabricate(:post, topic: private_message, user: author, post_number: 2) }

    it "doesn't update post_count for a reply" do
      expect {
        PostDestroyer.new(admin, second_post).destroy
        author.reload
      }.to_not change { author.post_count }

      expect { PostDestroyer.new(admin, second_post).recover }.to_not change { author.post_count }
    end

    it "doesn't update topic_count for first post" do
      expect {
        PostDestroyer.new(admin, first_post).destroy
        author.reload
      }.to_not change { author.topic_count }
      expect(author.post_count).to eq(0) # also unchanged
    end

    it "triggers the extensibility events" do
      events = DiscourseEvent.track_events { PostDestroyer.new(admin, first_post).destroy }.last(2)

      expect(events[0][:event_name]).to eq(:post_destroyed)
      expect(events[0][:params].first).to eq(first_post)

      expect(events[1][:event_name]).to eq(:topic_destroyed)
      expect(events[1][:params].first).to eq(first_post.topic)
    end

    it "does not log a personal message view" do
      SiteSetting.log_personal_messages_views = true
      Fabricate(:topic_web_hook)
      StaffActionLogger.any_instance.expects(:log_check_personal_message).never
      PostDestroyer.new(admin, first_post).destroy
    end
  end

  describe "deleting a post directly after a whisper" do
    before { SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}" }

    it "does not set Topic#last_post_user_id to a whisper's author" do
      post_1 = create_post(topic: post.topic, user: moderator)
      create_post(topic: post.topic, user: Fabricate(:user), post_type: Post.types[:whisper])
      whisper_2 =
        create_post(topic: post.topic, user: Fabricate(:user), post_type: Post.types[:whisper])

      PostDestroyer.new(admin, whisper_2).destroy

      expect(post.topic.reload.last_post_user_id).to eq(post_1.user.id)
    end
  end

  describe "deleting the second post in a topic" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    let!(:post) { create_post(user: user) }
    let(:topic) { post.topic }
    fab!(:second_user) { coding_horror }
    let!(:second_post) { create_post(topic: topic, user: second_user) }

    before do
      PostDestroyer.new(moderator, second_post).destroy
      topic.reload
    end

    it "resets the last_poster_id back to the OP" do
      expect(topic.last_post_user_id).to eq(user.id)
    end

    it "resets the last_posted_at back to the OP" do
      expect(topic.last_posted_at.to_i).to eq(post.created_at.to_i)
    end

    it "resets the highest_post_number" do
      expect(topic.highest_post_number).to eq(post.post_number)
    end

    context "with topic_user" do
      let(:topic_user) { second_user.topic_users.find_by(topic_id: topic.id) }

      it "clears the posted flag for the second user" do
        expect(topic_user.posted?).to eq(false)
      end

      it "sets the second user's last_read_post_number back to 1" do
        expect(topic_user.last_read_post_number).to eq(1)
      end
    end
  end

  describe "deleting a post belonging to a deleted topic" do
    let!(:topic) { post.topic }
    let(:author) { post.user }

    before do
      topic.trash!(admin)
      post.reload
    end

    context "as a moderator" do
      before { PostDestroyer.new(moderator, post).destroy }

      it "deletes the post" do
        expect(post.deleted_at).to be_present
        expect(post.deleted_by).to eq(moderator)
        expect(author.user_stat.post_count).to eq(0)
      end
    end

    context "as an admin" do
      subject(:destroyer) { PostDestroyer.new(admin, post).destroy }

      it "deletes the post" do
        destroyer
        expect(post.deleted_at).to be_present
        expect(post.deleted_by).to eq(admin)
      end

      it "creates a new user history entry" do
        expect { destroyer }.to change { UserHistory.count }.by(1)
      end

      it "triggers a extensibility event" do
        events = DiscourseEvent.track_events { destroyer }

        expect(events[0][:event_name]).to eq(:post_destroyed)
        expect(events[0][:params].first).to eq(post)
      end
    end
  end

  describe "deleting a reply belonging to a deleted topic" do
    let!(:topic) { post.topic }
    let!(:reply) { create_post(topic_id: topic.id, user: post.user) }
    let(:author) { reply.user }

    before do
      topic.trash!(admin)
      post.reload
      reply.reload
    end

    context "as a moderator" do
      subject(:destroyer) { PostDestroyer.new(moderator, reply).destroy }

      it "deletes the reply" do
        destroyer
        expect(reply.deleted_at).to be_present
        expect(reply.deleted_by).to eq(moderator)
      end

      it "doesn't decrement post_count again" do
        expect { destroyer }.to_not change { author.user_stat.post_count }
      end
    end

    context "as an admin" do
      subject(:destroyer) { PostDestroyer.new(admin, reply).destroy }

      it "deletes the post" do
        destroyer
        expect(reply.deleted_at).to be_present
        expect(reply.deleted_by).to eq(admin)
      end

      it "doesn't decrement post_count again" do
        expect { destroyer }.to_not change { author.user_stat.post_count }
      end

      it "creates a new user history entry" do
        expect { destroyer }.to change { UserHistory.count }.by(1)
      end
    end
  end

  it "deletes a post belonging to a non-existent topic" do
    DB.exec("DELETE FROM topics WHERE id = ?", post.topic_id)
    post.reload

    PostDestroyer.new(admin, post).destroy

    expect(post.deleted_at).to be_present
    expect(post.deleted_by).to eq(admin)
  end

  describe "after delete" do
    fab!(:coding_horror) { coding_horror }
    fab!(:post) { Fabricate(:post, raw: "Hello @CodingHorror") }

    it "enqueues an update of featured topic users" do
      expect_enqueued_with(job: :feature_topic_users, args: { topic_id: post.topic_id }) do
        PostDestroyer.new(moderator, post).destroy
      end
    end

    context "with a reply" do
      fab!(:reply) { Fabricate(:basic_reply, user: coding_horror, topic: post.topic) }
      let!(:post_reply) { PostReply.create(post_id: post.id, reply_post_id: reply.id) }

      it "changes the post count of the topic" do
        post.reload
        expect {
          PostDestroyer.new(moderator, reply).destroy
          post.topic.reload
        }.to change(post.topic, :posts_count).by(-1)
      end

      it "lowers the reply_count when the reply is deleted" do
        expect { PostDestroyer.new(moderator, reply).destroy }.to change(
          post.post_replies,
          :count,
        ).by(-1)
      end

      it "increases the post number across deletion gaps" do
        PostDestroyer.new(moderator, reply).destroy
        p = Fabricate(:post, user: post.user, topic: post.topic)
        expect(p.post_number).to eq(3)
      end
    end
  end

  describe "@mentions" do
    it "removes notifications when deleted" do
      Jobs.run_immediately!
      user = Fabricate(:evil_trout)
      post = create_post(raw: "Hello @eviltrout")
      expect { PostDestroyer.new(moderator, post).destroy }.to change(
        user.notifications,
        :count,
      ).by(-1)
    end
  end

  describe "post actions" do
    let(:second_post) { Fabricate(:post, topic_id: post.topic_id) }
    let(:flag_result) { PostActionCreator.off_topic(moderator, second_post) }
    let!(:flag) { flag_result.post_action }

    before { Jobs::SendSystemMessage.clear }

    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        enable_dsa_reporting
        SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      end

      it "includes appeal instructions in the deletion notice" do
        PostDestroyer.new(moderator, second_post).destroy
        args = Jobs::SendSystemMessage.jobs.last["args"][0].with_indifferent_access
        Jobs::SendSystemMessage.new.execute(args)

        expect(Post.last.raw).to include("To appeal this decision, contact appeals@example.com")
      end
    end

    it "deletes public post actions and agrees with flags" do
      url = second_post.url
      PostDestroyer.new(moderator, second_post).destroy

      off_topic = PostAction.find_by(id: flag.id)
      expect(off_topic).not_to eq(nil)
      expect(off_topic.agreed_at).not_to eq(nil)

      second_post.reload
      expect(second_post.off_topic_count).to eq(1)

      jobs = Jobs::SendSystemMessage.jobs
      expect(jobs.size).to eq(1)

      Jobs::SendSystemMessage.new.execute(jobs[0]["args"][0].with_indifferent_access)

      expect(Post.last.raw).to eq(
        I18n.t(
          "system_messages.flags_agreed_and_post_deleted.text_body_template",
          flagged_post_raw_content: second_post.raw,
          url: url,
          flag_reason:
            I18n.t(
              "flag_reasons.#{PostActionType.flag_types[off_topic.post_action_type_id]}",
              locale: SiteSetting.default_locale,
              base_path: Discourse.base_path,
            ),
          site_name: SiteSetting.title,
          base_url: Discourse.base_url,
        ).strip,
      )
    end

    it "does not send the flags_agreed_and_post_deleted message for system deletions" do
      expect(ReviewableFlaggedPost.pending.count).to eq(1)
      PostDestroyer.new(Discourse.system_user, second_post, context: "Automated testing").destroy
      expect(Jobs::SendSystemMessage.jobs.size).to eq(0)
      expect(ReviewableFlaggedPost.pending.count).to eq(0)
    end

    it "does not send the flags_agreed_and_post_deleted message for author deletions" do
      SiteSetting.delete_removed_posts_after = 0
      expect(ReviewableFlaggedPost.pending.count).to eq(1)
      PostDestroyer.new(second_post.user, second_post).destroy
      expect(Jobs::SendSystemMessage.jobs.size).to eq(0)
      expect(ReviewableFlaggedPost.pending.count).to eq(0)
    end

    it "does not send the flags_agreed_and_post_deleted message when flags were ignored" do
      expect(ReviewableFlaggedPost.pending.count).to eq(1)
      flag_result.reviewable.perform(moderator, :ignore_and_do_nothing)
      second_post.reload
      expect(ReviewableFlaggedPost.pending.count).to eq(0)

      PostDestroyer.new(moderator, second_post).destroy
      expect(Jobs::SendSystemMessage.jobs.size).to eq(0)
    end

    it "does not send the flags_agreed_and_post_deleted message when flags are deferred" do
      expect(ReviewableFlaggedPost.pending.count).to eq(1)
      PostDestroyer.new(moderator, second_post, defer_flags: true).destroy
      expect(Jobs::SendSystemMessage.jobs.size).to eq(0)
      expect(ReviewableFlaggedPost.pending.count).to eq(0)
    end

    context "when the flagged post is potentially illegal" do
      before { ReviewableFlaggedPost.pending.update_all(potentially_illegal: true) }

      it "does not automatically mark it as ignored or approved" do
        expect { PostDestroyer.new(moderator, second_post).destroy }.not_to change {
          ReviewableFlaggedPost.pending.count
        }
        expect(Jobs::SendSystemMessage.jobs).to be_empty
      end

      context "when deleting a reply with a reviewable option and notify_users_after_responses_deleted_on_flagged_post enabled" do
        let(:parent_reviewable) { flag_result.reviewable }
        let(:reply_reviewable) { second_post.reviewable_flag }

        before { SiteSetting.notify_users_after_responses_deleted_on_flagged_post = true }

        it "does not ignore a potentially illegal flag on the reply" do
          expect {
            PostDestroyer.new(moderator, second_post, reviewable_id: parent_reviewable.id).destroy
          }.not_to change { reply_reviewable.reload.pending? }
        end
      end
    end

    context "when custom flags" do
      fab!(:custom_flag) { Fabricate(:flag, name: "custom flag", notify_type: true) }
      let(:third_post) { Fabricate(:post, topic_id: post.topic_id) }

      it "sends the user a translated message" do
        PostActionCreator.new(
          moderator,
          third_post,
          custom_flag.id,
          is_warning: false,
          flag_topic: true,
        ).perform
        PostDestroyer.new(moderator, third_post, { reviewable_id: Reviewable.last.id }).destroy
        jobs = Jobs::SendSystemMessage.jobs
        expect(jobs.size).to eq(1)

        Jobs::SendSystemMessage.new.execute(jobs[0]["args"][0].with_indifferent_access)

        expect(Post.last.raw).to match("custom flag")
        custom_flag.destroy!
      end
    end
  end

  describe "user actions" do
    let(:codinghorror) { coding_horror }
    let(:second_post) { Fabricate(:post, topic_id: post.topic_id) }

    def create_user_action(action_type)
      UserAction.log_action!(
        action_type: action_type,
        user_id: codinghorror.id,
        acting_user_id: codinghorror.id,
        target_topic_id: second_post.topic_id,
        target_post_id: second_post.id,
      )
    end

    it "deletes the user actions" do
      like = create_user_action(UserAction::LIKE)

      PostDestroyer.new(moderator, second_post).destroy

      expect(UserAction.find_by(id: like.id)).to be_nil
    end
  end

  describe "topic links" do
    fab!(:first_post, :post)
    let!(:topic) { first_post.topic }
    let!(:second_post) { Fabricate(:post_with_external_links, topic: topic) }

    before { TopicLink.extract_from(second_post) }

    it "destroys topic links when a moderator destroys the post" do
      PostDestroyer.new(moderator, second_post.reload).destroy
      expect(topic.topic_links.count).to eq(0)
    end

    it "destroys topic links when the user destroys the post" do
      PostDestroyer.new(second_post.user, second_post.reload).destroy
      expect(topic.topic_links.count).to eq(0)
    end
  end

  describe "internal links" do
    fab!(:topic)
    let!(:second_post) { Fabricate(:post, topic: topic) }
    fab!(:other_topic, :topic)
    let!(:other_post) { Fabricate(:post, topic: other_topic) }
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    let!(:base_url) { URI.parse(Discourse.base_url) }
    let!(:guardian) { Guardian.new }
    let!(:url) do
      "http://#{base_url.host}/t/#{other_topic.slug}/#{other_topic.id}/#{other_post.post_number}"
    end

    it "destroys internal links when the author deletes the post" do
      new_post = Post.create!(user: user, topic: topic, raw: "Link to other topic:\n\n#{url}\n")
      TopicLink.extract_from(new_post)

      link_counts = TopicLink.counts_for(guardian, other_topic.reload, [other_post])
      expect(link_counts.count).to eq(1)

      PostDestroyer.new(user, new_post).destroy

      updated_link_counts = TopicLink.counts_for(guardian, other_topic.reload, [other_post])
      expect(updated_link_counts.count).to eq(0)
    end

    it "destroys internal links when a moderator deletes the post" do
      new_post = create_post(user: user, topic: topic, raw: "Link to other topic:\n\n#{url}\n")
      TopicLink.extract_from(new_post)
      link_counts = TopicLink.counts_for(guardian, other_topic.reload, [other_post])
      expect(link_counts.count).to eq(1)

      PostDestroyer.new(moderator, new_post).destroy
      TopicLink.extract_from(new_post)
      updated_link_counts = TopicLink.counts_for(guardian, other_topic, [other_post])

      expect(updated_link_counts.count).to eq(0)
    end
  end

  describe ".delete_with_replies" do
    subject(:delete_with_replies) do
      PostDestroyer.delete_with_replies(reporter, post, defer_reply_flags: defer_reply_flags)
    end

    fab!(:post)
    let(:reporter) { Fabricate(:moderator) }
    let(:reply) { Fabricate(:post, topic: post.topic) }
    let(:reviewable_reply) { PostActionCreator.off_topic(reporter, reply).reviewable }

    before do
      post.update(replies: [reply])
      PostActionCreator.off_topic(reporter, post)
      reviewable_reply
    end

    it "deletes hidden descendants when performed by a moderator" do
      hidden_reply = Fabricate(:post, topic: post.topic, hidden: true)
      PostReply.create!(post: reply, reply: hidden_reply)
      PostDestroyer.delete_with_replies(reporter, post)
      expect(
        Post
          .with_deleted
          .where(id: [post.id, reply.id, hidden_reply.id])
          .where.not(deleted_at: nil)
          .pluck(:id),
      ).to contain_exactly(post.id, reply.id, hidden_reply.id)
    end

    context "when deferring reply flags" do
      let(:defer_reply_flags) { true }

      it "ignores flagged replies" do
        delete_with_replies
        expect(reviewable_reply.reload).to be_ignored
      end
    end

    context "when not deferring reply flags" do
      let(:defer_reply_flags) { false }

      it "approves flagged replies" do
        delete_with_replies
        expect(reviewable_reply.reload).to be_approved
      end

      it "uses the flagged reply's own notice title when notifications for replies removed with a parent are disabled" do
        SiteSetting.notify_users_after_responses_deleted_on_flagged_post = false
        Jobs::SendSystemMessage.clear

        PostDestroyer.delete_with_replies(
          reporter,
          post,
          post.reviewable_flag.id,
          defer_reply_flags: false,
          message_options: {
            message_title: "Parent moderation decision",
          },
        )

        notices = Jobs::SendSystemMessage.jobs.map { |job| job["args"].first }
        expect(notices.size).to eq(2)
        parent_notice = notices.find { |notice| notice["user_id"] == post.user_id }
        Jobs::SendSystemMessage.new.perform(parent_notice)
        expect(Post.last.topic.title).to eq("Parent moderation decision")

        reply_notice = notices.find { |notice| notice["user_id"] == reply.user_id }
        Jobs::SendSystemMessage.new.perform(reply_notice)
        expect(Post.last.topic.title).to eq(
          I18n.t("system_messages.flags_agreed_and_post_deleted.subject_template"),
        )
      end

      it "uses the flagged reply's own notice title when no parent reviewable ID is passed" do
        SiteSetting.notify_users_after_responses_deleted_on_flagged_post = true
        Jobs::SendSystemMessage.clear

        PostDestroyer.delete_with_replies(
          reporter,
          post,
          defer_reply_flags: false,
          message_options: {
            message_title: "Parent moderation decision",
          },
        )

        notices = Jobs::SendSystemMessage.jobs.map { |job| job["args"].first }
        expect(notices.size).to eq(2)
        parent_notice = notices.find { |notice| notice["user_id"] == post.user_id }
        Jobs::SendSystemMessage.new.perform(parent_notice)
        expect(Post.last.topic.title).to eq("Parent moderation decision")

        reply_notice = notices.find { |notice| notice["user_id"] == reply.user_id }
        Jobs::SendSystemMessage.new.perform(reply_notice)
        expect(Post.last.topic.title).to eq(
          I18n.t("system_messages.flags_agreed_and_post_deleted.subject_template"),
        )
      end
    end
  end

  describe "featured topics for user_profiles" do
    fab!(:user)

    it "clears the user_profiles featured_topic column" do
      user.user_profile.update(featured_topic: post.topic)
      PostDestroyer.new(admin, post).destroy
      expect(user.user_profile.reload.featured_topic).to eq(nil)
    end
  end

  describe "permanent destroy" do
    fab!(:private_message_topic)
    fab!(:private_post) { Fabricate(:private_message_post, topic: private_message_topic) }
    fab!(:post_action) { Fabricate(:post_action, post: private_post) }
    fab!(:reply) { Fabricate(:private_message_post, topic: private_message_topic) }
    fab!(:post_revision) { Fabricate(:post_revision, post: private_post) }
    fab!(:upload1) { Fabricate(:upload_s3, created_at: 5.hours.ago) }
    fab!(:upload_reference) { UploadReference.create(target: private_post, upload: upload1) }

    it "destroys the post and topic if deleting first post" do
      PostDestroyer.new(reply.user, reply, permanent: true).destroy
      expect { reply.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect(private_message_topic.reload.persisted?).to be true

      PostDestroyer.new(private_post.user, private_post, permanent: true).destroy
      expect { private_post.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { private_message_topic.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { post_action.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { post_revision.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { upload_reference.reload }.to raise_error(ActiveRecord::RecordNotFound)

      Jobs::CleanUpUploads.new.reset_last_cleanup!
      SiteSetting.clean_orphan_uploads_grace_period_hours = 1
      Jobs::CleanUpUploads.new.execute({})
      expect { upload1.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "soft delete if not creator of post or not private message" do
      PostDestroyer.new(moderator, reply, permanent: true).destroy
      expect(reply.deleted_at).not_to eq(nil)

      PostDestroyer.new(post.user, post, permanent: true).destroy
      expect(post.user_deleted).to be true

      expect(post_revision.reload.persisted?).to be true
    end

    it "destroys the post when force_destroy is true for soft deleted topics" do
      Fabricate(:topic_web_hook)

      post = Fabricate(:post)
      topic = post.topic

      PostDestroyer.new(moderator, post).destroy
      post = Post.with_deleted.find_by(id: post.id)
      expect(post).not_to eq(nil)

      PostDestroyer.new(moderator, post, force_destroy: true).destroy
      post = Post.with_deleted.find_by(id: post.id)
      expect(post).to eq(nil)

      topic = Topic.with_deleted.find_by(id: topic.id)
      expect(topic).to eq(nil)
    end

    it "destroys the post when force_destroy is true for regular posts" do
      PostDestroyer.new(moderator, reply, force_destroy: true).destroy
      expect { reply.reload }.to raise_error(ActiveRecord::RecordNotFound)

      regular_post = Fabricate(:post)
      topic = regular_post.topic

      PostDestroyer.new(moderator, regular_post, force_destroy: true).destroy
      expect { regular_post.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { topic.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "destroys the post when force_destroy is true for posts by deleted users" do
      regular_post = Fabricate(:post, post_number: 2)
      UserDestroyer.new(admin).destroy(regular_post.user, delete_posts: true)
      regular_post.reload

      PostDestroyer.new(moderator, regular_post, force_destroy: true).destroy
      expect { regular_post.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "publishes messages to subscribers" do
    # timestamps are rounded because postgres truncates the timestamp. that would cause the comparison if we compared
    # these timestamps with the one read from the database
    fab!(:first_post) { Fabricate(:post, created_at: 10.days.ago.round) }
    fab!(:walter_white)
    let!(:topic) { first_post.topic }
    let!(:reply) do
      Fabricate(:post, topic: topic, created_at: 5.days.ago.round, user: coding_horror)
    end
    let!(:expendable_reply) do
      Fabricate(:post, topic: topic, created_at: 2.days.ago.round, user: walter_white)
    end

    it "when a post is destroyed publishes updated topic stats" do
      expect(topic.reload.posts_count).to eq(3)

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          PostDestroyer.new(moderator, expendable_reply, force_destroy: true).destroy
        end

      expect { expendable_reply.reload }.to raise_error(ActiveRecord::RecordNotFound)

      stats_message = messages.select { |msg| msg.data[:type] == :stats }.first
      expect(stats_message).to be_present
      expect(stats_message.data[:posts_count]).to eq(2)
      expect(stats_message.data[:last_posted_at]).to eq(reply.created_at.as_json)
      expect(stats_message.data[:last_poster]).to eq(
        BasicUserSerializer.new(reply.user, root: false).as_json,
      )
    end

    it "when a post is deleted publishes updated topic stats" do
      expect(topic.reload.posts_count).to eq(3)

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          PostDestroyer.new(moderator, expendable_reply).destroy
        end

      expect(expendable_reply.reload.deleted_at).not_to eq(nil)

      stats_message = messages.select { |msg| msg.data[:type] == :stats }.first
      expect(stats_message).to be_present
      expect(stats_message.data[:posts_count]).to eq(2)
      expect(stats_message.data[:last_posted_at]).to eq(reply.created_at.as_json)
      expect(stats_message.data[:last_poster]).to eq(
        BasicUserSerializer.new(reply.user, root: false).as_json,
      )
    end

    it "when a post is recovered publishes update topic stats" do
      expect(topic.reload.posts_count).to eq(3)

      PostDestroyer.new(moderator, expendable_reply).destroy
      expect(topic.reload.posts_count).to eq(2)

      expendable_reply.reload

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          PostDestroyer.new(admin, expendable_reply).recover
        end

      expect(topic.reload.posts_count).to eq(3)

      stats_message = messages.select { |msg| msg.data[:type] == :stats }.first
      expect(stats_message).to be_present
      expect(stats_message.data[:posts_count]).to eq(3)
      expect(stats_message.data[:last_posted_at]).to eq(expendable_reply.created_at.as_json)
      expect(stats_message.data[:last_poster]).to eq(
        BasicUserSerializer.new(expendable_reply.user, root: false).as_json,
      )
    end
  end

  describe "mailing_list_mode emails on recovery" do
    fab!(:topic)
    fab!(:post_1) { Fabricate(:post, topic: topic) }
    fab!(:post_2) { Fabricate(:post, topic: topic) }

    it "enqueues the notify_mailing_list_subscribers_job for the post" do
      PostDestroyer.new(admin, post_2).destroy
      post_2.reload
      expect_enqueued_with(job: :notify_mailing_list_subscribers, args: { post_id: post_2.id }) do
        PostDestroyer.new(admin, post_2).recover
      end
    end

    it "enqueues the notify_mailing_list_subscribers_job for the op" do
      PostDestroyer.new(admin, post_1).destroy
      post_1.reload
      expect_enqueued_with(job: :notify_mailing_list_subscribers, args: { post_id: post_1.id }) do
        PostDestroyer.new(admin, post_1).recover
      end
    end
  end

  describe "deleting a last reply" do
    let!(:topic) { post.topic }
    let!(:second_last_reply) do
      freeze_time 1.day.from_now
      create_post(topic:, user: coding_horror)
    end
    fab!(:user)
    let!(:last_reply) do
      freeze_time 2.days.from_now
      create_post(topic:, user:)
    end

    context "when deleting by the creator" do
      before { PostDestroyer.new(user, last_reply).destroy }

      it "resets the topic's bumped_at" do
        topic.reload

        expect(topic.bumped_at).to eq_time(second_last_reply.created_at)
      end

      it "still can see the post" do
        last_reply.reload

        expect(last_reply.deleted_at).to be_blank
        expect(last_reply.deleted_by).to be_blank
        expect(last_reply.user_deleted).to eq(true)
        expect(last_reply.raw).to eq(I18n.t("js.post.deleted_by_author_simple"))
      end
    end

    context "when deleting by a staff user" do
      before { PostDestroyer.new(moderator, last_reply).destroy }

      it "resets the topic's bumped_at" do
        topic.reload

        expect(topic.bumped_at).to eq_time(second_last_reply.created_at)
      end
    end

    context "when recovering a deleted reply" do
      it "restores bumped_at when the last reply is recovered" do
        PostDestroyer.new(moderator, last_reply).destroy
        PostDestroyer.new(moderator, last_reply.reload).recover
        topic.reload

        expect(topic.bumped_at).to eq_time(last_reply.created_at)
      end

      it "restores bumped_at when a user-deleted reply is recovered" do
        PostDestroyer.new(user, last_reply).destroy
        PostDestroyer.new(user, last_reply.reload).recover
        topic.reload

        expect(topic.bumped_at).to eq_time(last_reply.created_at)
      end

      context "when the recovered post is not the last reply" do
        let!(:newer_reply) do
          freeze_time 3.days.from_now
          create_post(topic:, user: coding_horror)
        end

        it "does not change bumped_at" do
          PostDestroyer.new(moderator, second_last_reply).destroy
          PostDestroyer.new(moderator, second_last_reply.reload).recover
          topic.reload

          expect(topic.bumped_at).to eq_time(newer_reply.created_at)
        end
      end
    end
  end

  describe "members of delete_all_posts_and_topics_allowed_groups" do
    fab!(:group)
    fab!(:group_member, :user)

    before do
      group.add(group_member)
      SiteSetting.delete_all_posts_and_topics_allowed_groups = "1|2|#{group.id}"
    end

    it "deletes another user's reply" do
      reply = create_post(topic: post.topic, user: coding_horror)

      PostDestroyer.new(group_member, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(reply.user_deleted).to eq(false)
    end

    it "deletes the topic along with the first post" do
      PostDestroyer.new(group_member, post).destroy

      expect(post.reload.deleted_at).to be_present
      expect(Topic.with_deleted.find(post.topic_id).deleted_at).to be_present
    end

    it "recovers another user's deleted reply" do
      reply = create_post(topic: post.topic, user: coding_horror)
      PostDestroyer.new(moderator, reply).destroy

      PostDestroyer.new(group_member, reply.reload).recover

      expect(reply.reload.deleted_at).to eq(nil)
    end

    it "recovers the topic along with the first post" do
      PostDestroyer.new(moderator, post).destroy

      PostDestroyer.new(group_member, post.reload).recover

      expect(post.reload.deleted_at).to eq(nil)
      expect(post.topic.deleted_at).to eq(nil)
    end
  end

  it "leaves the topic deleted when recovering a first post the user cannot recover" do
    PostDestroyer.new(moderator, post).destroy

    PostDestroyer.new(coding_horror, post.reload).recover

    expect(post.reload.deleted_at).to be_present
    expect(Topic.with_deleted.find(post.topic_id).deleted_at).to be_present
  end

  it "leaves the topic deleted when its author recovers a first post staff trashed" do
    PostDestroyer.new(moderator, post).destroy

    PostDestroyer.new(post.user, post.reload).recover

    expect(post.reload.deleted_at).to be_present
    expect(Topic.with_deleted.find(post.topic_id).deleted_at).to be_present
  end
end
