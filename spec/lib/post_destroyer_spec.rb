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

  describe "immediate own-content deletion" do
    fab!(:trusted_author) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:ordinary_author) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:trusted_group, :group)

    before do
      SiteSetting.delete_removed_posts_after = 24
      trusted_group.add(trusted_author)
      SiteSetting.immediately_delete_own_posts_and_topics_allowed_groups = trusted_group.id.to_s
    end

    let(:custom_notice) do
      {
        "type" => Post.notices[:custom],
        "raw" => "Please follow the community guidelines.",
        "cooked" => "<p>Please follow the community guidelines.</p>",
        "created_by_user_id" => moderator.id,
      }
    end

    it "preserves a staff notice across immediate author withdrawal and recovery" do
      reply = create_post(topic: post.topic, user: trusted_author)
      reply.custom_fields[Post::NOTICE] = custom_notice
      reply.save_custom_fields

      expect(reply.reload.custom_fields[Post::NOTICE]).to eq(custom_notice)

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload).to be_trashed
      expect(reply.custom_fields[Post::NOTICE]).to eq(custom_notice)

      PostDestroyer.new(trusted_author, reply).recover

      expect(reply.reload).not_to be_trashed
      expect(reply.custom_fields[Post::NOTICE]).to eq(custom_notice)
    end

    it "preserves a staff notice when staff recover an author-withdrawn reply" do
      reply = create_post(topic: post.topic, user: trusted_author)
      reply.custom_fields[Post::NOTICE] = custom_notice
      reply.save_custom_fields

      expect(reply.reload.custom_fields[Post::NOTICE]).to eq(custom_notice)

      PostDestroyer.new(trusted_author, reply).destroy
      PostDestroyer.new(moderator, reply).recover

      expect(reply.reload).not_to be_trashed
      expect(reply.custom_fields[Post::NOTICE]).to eq(custom_notice)
    end

    it "retains existing staff notice removal behaviour for moderator deletion" do
      reply = create_post(topic: post.topic, user: trusted_author)
      reply.custom_fields[Post::NOTICE] = custom_notice
      reply.save_custom_fields

      expect(reply.reload.custom_fields[Post::NOTICE]).to eq(custom_notice)

      PostDestroyer.new(moderator, reply).destroy

      expect(reply.reload).to be_trashed
      expect(reply.custom_fields[Post::NOTICE]).to be_nil
    end

    it "continues to remove automatic notices during immediate author withdrawal" do
      reply = create_post(topic: post.topic, user: trusted_author)

      reply.custom_fields[Post::NOTICE] = {
        type: Post.notices[:returning_user],
        last_posted_at: 1.day.ago,
      }
      reply.save_custom_fields

      expect(reply.reload.custom_fields[Post::NOTICE]["type"]).to eq(Post.notices[:returning_user])

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload).to be_trashed
      expect(reply.custom_fields[Post::NOTICE]).to be_nil

      PostDestroyer.new(trusted_author, reply).recover

      expect(reply.reload).not_to be_trashed
      expect(reply.custom_fields[Post::NOTICE]).to be_nil
    end

    shared_examples "restored reply relationships" do |withdraw_first, recover_first|
      it "restores reply relationships when withdrawing #{withdraw_first} first and recovering #{recover_first} first" do
        parent = create_post(topic: post.topic, user: trusted_author)

        child =
          create_post(
            topic: post.topic,
            user: trusted_author,
            reply_to_post_number: parent.post_number,
          )

        expect(parent.reload.reply_count).to eq(1)
        expect(parent.replies.pluck(:id)).to eq([child.id])

        withdrawal_order = withdraw_first == :parent ? [parent, child] : [child, parent]

        withdrawal_order.each { |reply| PostDestroyer.new(trusted_author, reply.reload).destroy }

        expect(parent.reload).to be_trashed
        expect(child.reload).to be_trashed

        recovery_order = recover_first == :parent ? [parent, child] : [child, parent]

        recovery_order.each { |reply| PostDestroyer.new(trusted_author, reply.reload).recover }

        expect(parent.reload).not_to be_trashed
        expect(child.reload).not_to be_trashed
        expect(child.reply_to_post_number).to eq(parent.post_number)

        expect(parent.replies.pluck(:id)).to eq([child.id])
        expect(parent.post_replies.count).to eq(1)
        expect(parent.reply_count).to eq(1)
      end
    end

    include_examples "restored reply relationships", :parent, :parent
    include_examples "restored reply relationships", :parent, :child
    include_examples "restored reply relationships", :child, :parent
    include_examples "restored reply relationships", :child, :child

    it "restores quoted reply relationships when the quoted post is recovered last" do
      parent = create_post(topic: post.topic, user: trusted_author)

      child =
        create_post(
          topic: post.topic,
          user: trusted_author,
          raw:
            "[quote=\"#{parent.user.username}, post:#{parent.post_number}, topic:#{parent.topic_id}\"]\nquoted content\n[/quote]\nA quoted reply",
        )

      expect(child.reply_to_post_number).to be_nil
      expect(parent.reload.reply_count).to eq(1)
      expect(parent.replies.pluck(:id)).to eq([child.id])

      PostDestroyer.new(trusted_author, parent.reload).destroy
      PostDestroyer.new(trusted_author, child.reload).destroy

      PostDestroyer.new(trusted_author, child.reload).recover
      PostDestroyer.new(trusted_author, parent.reload).recover

      expect(parent.reload.replies.pluck(:id)).to eq([child.id])
      expect(parent.post_replies.count).to eq(1)
      expect(parent.reply_count).to eq(1)
    end

    it "does not restore reply relationships to moderator-deleted parents during author recovery" do
      parent = create_post(topic: post.topic, user: trusted_author)

      child =
        create_post(
          topic: post.topic,
          user: trusted_author,
          reply_to_post_number: parent.post_number,
        )

      expect(parent.post_replies.count).to eq(1)

      PostDestroyer.new(moderator, parent.reload).destroy
      PostDestroyer.new(trusted_author, child.reload).destroy

      PostDestroyer.new(trusted_author, child.reload).recover

      expect(child.reload).not_to be_trashed
      expect(parent.reload).to be_trashed
      expect(parent.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
      expect(parent.post_replies.count).to eq(0)
      expect(parent.reply_count).to eq(0)
    end

    it "preserves incoming links and click history during immediate author withdrawal" do
      reply = create_post(topic: post.topic, user: trusted_author)
      source = create_post

      link = Fabricate(:topic_link, post: source, link_topic: reply.topic, link_post: reply)

      click = Fabricate(:topic_link_click, topic_link: link)
      viewer = Guardian.new

      expect(TopicLink.counts_for(viewer, source.topic, [source])[source.id]).to be_present

      PostDestroyer.new(trusted_author, reply.reload).destroy

      expect(reply.reload).to be_trashed
      expect(TopicLink.exists?(link.id)).to eq(true)
      expect(TopicLinkClick.exists?(click.id)).to eq(true)

      expect(TopicLink.counts_for(viewer, source.topic, [source])[source.id]).to be_blank

      expect(TopicLink.topic_map(viewer, source.topic_id)).to be_empty

      PostDestroyer.new(trusted_author, reply.reload).recover

      expect(reply.reload).not_to be_trashed
      expect(link.reload.clicks).to eq(1)
      expect(TopicLinkClick.exists?(click.id)).to eq(true)

      expect(TopicLink.counts_for(viewer, source.topic, [source])[source.id]).to be_present

      expect(TopicLink.topic_map(viewer, source.topic_id).first.clicks).to eq(1)
    end

    it "continues to remove incoming links during moderator deletion" do
      reply = create_post(topic: post.topic, user: trusted_author)

      link = Fabricate(:topic_link, post: create_post, link_topic: reply.topic, link_post: reply)

      click = Fabricate(:topic_link_click, topic_link: link)

      PostDestroyer.new(moderator, reply.reload).destroy

      expect(reply.reload).to be_trashed
      expect(TopicLink.exists?(link.id)).to eq(false)
      expect(TopicLinkClick.exists?(click.id)).to eq(false)
    end

    it "preserves scheduled slow mode expiry during author withdrawal and recovery" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic
      topic.update!(slow_mode_seconds: 300)

      timer =
        Fabricate(
          :topic_timer,
          topic: topic,
          user: moderator,
          status_type: TopicTimer.types[:clear_slow_mode],
          execute_at: 1.hour.from_now,
        )

      PostDestroyer.new(trusted_author, first_post.reload).destroy

      freeze_time(timer.execute_at + 1.second)

      Jobs::ClearSlowMode.new.execute(topic_timer_id: timer.id)

      PostDestroyer.new(trusted_author, first_post.reload).recover

      expect(topic.reload).not_to be_trashed
      expect(first_post.reload).not_to be_trashed
      expect(topic.slow_mode_seconds).to eq(0)
      expect(timer.reload).to be_trashed
    end

    it "preserves scheduled moderator deletion during author withdrawal" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      timer =
        Fabricate(
          :topic_timer,
          topic: topic,
          user: moderator,
          status_type: TopicTimer.types[:delete],
          execute_at: 1.hour.from_now,
        )

      PostDestroyer.new(trusted_author, first_post.reload).destroy

      freeze_time(timer.execute_at + 1.second)

      Jobs::DeleteTopic.new.execute(topic_timer_id: timer.id)

      expect(topic.reload).to be_trashed
      expect(first_post.reload).to be_trashed
      expect(first_post.deleted_by_id).to eq(moderator.id)
      expect(timer.reload).to be_trashed

      expect(Guardian.new(trusted_author).can_recover_post?(first_post)).to eq(false)
    end

    it "preserves delayed author deletion when a timer is cancelled before a second deletion" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic
      original_raw = first_post.raw

      timer =
        Fabricate(
          :topic_timer,
          topic: topic,
          user: moderator,
          status_type: TopicTimer.types[:delete],
          execute_at: 1.hour.from_now,
        )

      PostDestroyer.new(trusted_author, first_post.reload).destroy

      expect(first_post.reload).not_to be_trashed
      expect(first_post.user_deleted?).to eq(true)
      expect(topic.reload).to be_closed

      deletion_stub = first_post.raw
      expect(deletion_stub).not_to eq(original_raw)

      timer.finish!(:cancelled, by_user: moderator)

      destroyer = PostDestroyer.new(trusted_author, first_post.reload)

      expect(destroyer.immediate_author_withdrawal?).to eq(false)

      destroyer.destroy

      expect(first_post.reload).not_to be_trashed
      expect(first_post.user_deleted?).to eq(true)
      expect(first_post.raw).to eq(deletion_stub)
      expect(first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil

      PostDestroyer.new(trusted_author, first_post.reload).recover

      expect(first_post.reload).not_to be_trashed
      expect(first_post.user_deleted?).to eq(false)
      expect(first_post.raw).to eq(original_raw)
      expect(topic.reload).not_to be_closed

      PostDestroyer.new(trusted_author, first_post.reload).destroy

      expect(first_post.reload).to be_trashed
      expect(first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_truthy
    end

    it "allows immediate author withdrawal after a deletion timer is cancelled" do
      first_post = create_post(user: trusted_author)

      timer =
        Fabricate(
          :topic_timer,
          topic: first_post.topic,
          user: moderator,
          status_type: TopicTimer.types[:delete],
        )

      timer.finish!(:cancelled, by_user: moderator)

      PostDestroyer.new(trusted_author, first_post.reload).destroy

      expect(first_post.reload).to be_trashed
      expect(first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_truthy
    end

    it "records an immediate withdrawal and removes its marker on recovery" do
      reply = create_post(topic: post.topic, user: trusted_author)

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_present

      PostDestroyer.new(trusted_author, reply).recover

      expect(reply.reload.deleted_at).to be_nil
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
    end

    it "does not replace a moderator deletion with a stale author withdrawal" do
      reply = create_post(topic: post.topic, user: trusted_author)

      stale_reply = Post.find(reply.id)
      author_destroyer = PostDestroyer.new(trusted_author, stale_reply)

      expect(author_destroyer.immediate_author_withdrawal?).to eq(true)

      PostDestroyer.new(moderator, reply).destroy

      moderator_deleted_at = reply.reload.deleted_at

      expect(reply.deleted_by_id).to eq(moderator.id)
      expect(stale_reply).not_to be_trashed

      author_destroyer.destroy

      expect(reply.reload.deleted_by_id).to eq(moderator.id)
      expect(reply.deleted_at).to eq_time(moderator_deleted_at)
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
      expect(Guardian.new(trusted_author).can_recover_post?(reply)).to eq(false)
    end

    it "restores original like activity and statistics after immediate withdrawal" do
      reply = create_post(topic: post.topic, user: trusted_author)
      like = PostActionCreator.like(coding_horror, reply).post_action

      activities =
        UserAction.where(
          target_post_id: reply.id,
          action_type: [UserAction::LIKE, UserAction::WAS_LIKED],
        )

      original =
        activities.order(:action_type).pluck(:action_type, :user_id, :acting_user_id, :created_at)

      expect(original.map(&:first)).to contain_exactly(UserAction::LIKE, UserAction::WAS_LIKED)

      likes_given = coding_horror.user_stat.reload.likes_given
      likes_received = trusted_author.user_stat.reload.likes_received

      freeze_time 1.hour.from_now

      PostDestroyer.new(trusted_author, reply.reload).destroy

      expect(activities).to be_empty
      expect(PostAction.exists?(like.id)).to eq(false)

      PostDestroyer.new(trusted_author, reply.reload).recover

      expect(PostAction.exists?(like.id)).to eq(true)
      expect(reply.reload.like_count).to eq(1)

      expect(
        activities.order(:action_type).pluck(:action_type, :user_id, :acting_user_id, :created_at),
      ).to eq(original)

      expect(coding_horror.user_stat.reload.likes_given).to eq(likes_given)
      expect(trusted_author.user_stat.reload.likes_received).to eq(likes_received)
    end

    it "restores only surviving likes when a moderator recovers an author-withdrawn topic" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      like = PostActionCreator.like(coding_horror, first_post).post_action
      removed_like = PostActionCreator.like(moderator, first_post).post_action

      PostActionDestroyer.destroy(moderator, first_post, :like)

      activities =
        UserAction.where(
          target_post_id: first_post.id,
          action_type: [UserAction::LIKE, UserAction::WAS_LIKED],
        )

      original =
        activities.order(:action_type).pluck(:action_type, :user_id, :acting_user_id, :created_at)

      expect(original.size).to eq(2)

      likes_given = coding_horror.user_stat.reload.likes_given
      likes_received = trusted_author.user_stat.reload.likes_received

      PostDestroyer.new(trusted_author, first_post.reload).destroy

      expect(topic.reload).to be_trashed
      expect(activities).to be_empty

      PostDestroyer.new(moderator, first_post.reload).recover

      expect(topic.reload).not_to be_trashed
      expect(PostAction.exists?(like.id)).to eq(true)
      expect(PostAction.exists?(removed_like.id)).to eq(false)
      expect(first_post.reload.like_count).to eq(1)

      expect(
        activities.order(:action_type).pluck(:action_type, :user_id, :acting_user_id, :created_at),
      ).to eq(original)

      expect(coding_horror.user_stat.reload.likes_given).to eq(likes_given)
      expect(trusted_author.user_stat.reload.likes_received).to eq(likes_received)
    end

    it "does not mark moderator-deleted replies as immediate author withdrawals" do
      reply = create_post(topic: post.topic, user: trusted_author)

      PostDestroyer.new(moderator, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
    end

    it "publishes the immediate topic recovery event only after the topic is restored" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      PostDestroyer.new(trusted_author, first_post).destroy

      expect(topic.reload).to be_trashed

      observed_topic_states = []

      allow(first_post).to receive(
        :publish_change_to_clients!,
      ).and_wrap_original do |original, type, *args|
        observed_topic_states << Topic.with_deleted.find(topic.id).trashed? if type == :recovered

        original.call(type, *args)
      end

      PostDestroyer.new(trusted_author, first_post.reload).recover

      expect(topic.reload).not_to be_trashed
      expect(observed_topic_states).to eq([false])
    end

    it "defers the immediate topic recovery event until the surrounding transaction commits" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      PostDestroyer.new(trusted_author, first_post).destroy

      recoveries = []

      allow(first_post).to receive(
        :publish_change_to_clients!,
      ).and_wrap_original do |original, type, *args|
        recoveries << args.first[:immediately_withdrawn] if type == :recovered
        original.call(type, *args)
      end

      Post.transaction(requires_new: true) do
        PostDestroyer.new(trusted_author, first_post.reload).recover

        expect(topic.reload).not_to be_trashed
        expect(recoveries).to be_empty
      end

      expect(recoveries).to eq([true])
    end

    it "does not publish the immediate topic recovery event when the transaction rolls back" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      PostDestroyer.new(trusted_author, first_post).destroy

      recoveries = []

      allow(first_post).to receive(
        :publish_change_to_clients!,
      ).and_wrap_original do |original, type, *args|
        recoveries << args.first[:immediately_withdrawn] if type == :recovered
        original.call(type, *args)
      end

      Post.transaction(requires_new: true) do
        PostDestroyer.new(trusted_author, first_post.reload).recover

        expect(topic.reload).not_to be_trashed

        raise ActiveRecord::Rollback
      end

      expect(first_post.reload).to be_trashed
      expect(topic.reload).to be_trashed
      expect(recoveries).to be_empty
    end

    it "defers the immediate withdrawal event until the surrounding transaction commits" do
      reply = create_post(topic: post.topic, user: trusted_author)
      channel = "/topic/#{reply.topic_id}"

      Post.transaction(requires_new: true) do
        messages =
          MessageBus.track_publish(channel) { PostDestroyer.new(trusted_author, reply).destroy }

        expect(reply.reload).to be_trashed

        withdrawals =
          messages.select do |message|
            message.data[:type] == :deleted && message.data[:id] == reply.id
          end

        expect(withdrawals).to be_empty
      end
    end

    it "publishes the immediate withdrawal event after the surrounding transaction commits" do
      reply = create_post(topic: post.topic, user: trusted_author)
      channel = "/topic/#{reply.topic_id}"

      messages =
        MessageBus.track_publish(channel) do
          Post.transaction(requires_new: true) { PostDestroyer.new(trusted_author, reply).destroy }
        end

      withdrawals =
        messages.select do |message|
          message.data[:type] == :deleted && message.data[:id] == reply.id
        end

      expect(withdrawals.size).to eq(1)
      expect(withdrawals.first.data[:immediately_withdrawn]).to eq(true)
    end

    it "does not publish the immediate withdrawal event when the surrounding transaction rolls back" do
      reply = create_post(topic: post.topic, user: trusted_author)
      channel = "/topic/#{reply.topic_id}"

      messages =
        MessageBus.track_publish(channel) do
          Post.transaction(requires_new: true) do
            PostDestroyer.new(trusted_author, reply).destroy

            expect(reply.reload).to be_trashed

            raise ActiveRecord::Rollback
          end
        end

      expect(reply.reload).not_to be_trashed

      withdrawals =
        messages.select do |message|
          message.data[:type] == :deleted && message.data[:id] == reply.id
        end

      expect(withdrawals).to be_empty
    end

    it "publishes the immediate withdrawal indicator on deletion and recovery" do
      reply = create_post(topic: post.topic, user: trusted_author)
      channel = "/topic/#{reply.topic_id}"

      messages =
        MessageBus.track_publish(channel) { PostDestroyer.new(trusted_author, reply).destroy }

      deleted =
        messages.find { |message| message.data[:type] == :deleted && message.data[:id] == reply.id }

      expect(deleted).to be_present
      expect(deleted.data[:immediately_withdrawn]).to eq(true)

      messages =
        MessageBus.track_publish(channel) { PostDestroyer.new(trusted_author, reply).recover }

      recovered =
        messages.find do |message|
          message.data[:type] == :recovered && message.data[:id] == reply.id
        end

      expect(recovered).to be_present
      expect(recovered.data[:immediately_withdrawn]).to eq(true)
    end

    it "does not publish the immediate withdrawal indicator for ordinary delayed deletion" do
      reply = create_post(topic: post.topic, user: ordinary_author)

      messages =
        MessageBus.track_publish("/topic/#{reply.topic_id}") do
          PostDestroyer.new(ordinary_author, reply).destroy
        end

      expect(reply.reload).not_to be_trashed
      expect(reply.user_deleted?).to eq(true)
      expect(messages.none? { |message| message.data[:immediately_withdrawn] }).to eq(true)
    end

    it "does not publish the immediate withdrawal indicator for moderator deletion and recovery" do
      reply = create_post(topic: post.topic, user: trusted_author)
      channel = "/topic/#{reply.topic_id}"

      messages = MessageBus.track_publish(channel) { PostDestroyer.new(moderator, reply).destroy }

      deleted =
        messages.find { |message| message.data[:type] == :deleted && message.data[:id] == reply.id }

      expect(deleted).to be_present
      expect(deleted.data).not_to have_key(:immediately_withdrawn)

      messages = MessageBus.track_publish(channel) { PostDestroyer.new(moderator, reply).recover }

      recovered =
        messages.find do |message|
          message.data[:type] == :recovered && message.data[:id] == reply.id
        end

      expect(recovered).to be_present
      expect(recovered.data).not_to have_key(:immediately_withdrawn)
    end

    it "immediately soft-deletes an eligible author's own reply" do
      reply = create_post(topic: post.topic, user: trusted_author)
      original_raw = reply.raw

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(reply.deleted_by_id).to eq(trusted_author.id)
      expect(reply.raw).to eq(original_raw)
    end

    it "immediately soft-deletes an eligible author's own topic" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      PostDestroyer.new(trusted_author, first_post).destroy

      expect(first_post.reload.deleted_at).to be_present
      expect(topic.reload.deleted_at).to be_present
    end

    it "allows an author to recover their immediately deleted reply" do
      reply = create_post(topic: post.topic, user: trusted_author)
      original_raw = reply.raw

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(Guardian.new(trusted_author).can_recover_post?(reply)).to be_truthy

      PostDestroyer.new(trusted_author, reply).recover

      expect(reply.reload.deleted_at).to be_nil
      expect(reply.raw).to eq(original_raw)
    end

    it "restores pending reviewables when an eligible author recovers their withdrawn reply" do
      reply = create_post(topic: post.topic, user: trusted_author)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      expect(reviewable).to be_pending

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(reviewable.reload).to be_ignored
      expect(reviewable.reviewable_scores.first.reviewed_by_id).to eq(Discourse.system_user.id)

      PostDestroyer.new(trusted_author, reply).recover

      expect(reply.reload.deleted_at).to be_nil
      expect(reply.user_deleted).to be_falsey
      expect(reviewable.reload).to be_pending
      expect(reviewable.reviewable_scores).to all(
        have_attributes(status: "pending", reviewed_by_id: nil, reviewed_at: nil),
      )
    end

    it "restores pending reviewables when a moderator recovers an author-withdrawn reply" do
      reply = create_post(topic: post.topic, user: trusted_author)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      expect(reviewable).to be_pending

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload).to be_trashed
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_truthy
      expect(reviewable.reload).to be_ignored
      expect(reviewable.reviewable_scores.first.reviewed_by_id).to eq(Discourse.system_user.id)

      PostDestroyer.new(moderator, reply.reload).recover

      expect(reply.reload).not_to be_trashed
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
      expect(reviewable.reload).to be_pending
      expect(reviewable.reviewable_scores).to all(
        have_attributes(status: "pending", reviewed_by_id: nil, reviewed_at: nil),
      )
    end

    it "preserves previously ignored reviewables when a moderator recovers an author-withdrawn reply" do
      reply = create_post(topic: post.topic, user: trusted_author)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      reviewable.perform(Discourse.system_user, :ignore_and_do_nothing)

      expect(reviewable.reload).to be_ignored

      freeze_time 1.hour.from_now

      PostDestroyer.new(trusted_author, reply.reload).destroy

      expect(reply.reload).to be_trashed

      PostDestroyer.new(moderator, reply.reload).recover

      expect(reply.reload).not_to be_trashed
      expect(reviewable.reload).to be_ignored
    end

    it "preserves reviewables ignored by the system before immediate author deletion" do
      reply = create_post(topic: post.topic, user: trusted_author)
      reviewable = PostActionCreator.spam(coding_horror, reply).reviewable

      reviewable.perform(Discourse.system_user, :ignore_and_do_nothing)

      expect(reviewable.reload).to be_ignored

      freeze_time 1.hour.from_now

      PostDestroyer.new(trusted_author, reply).destroy
      PostDestroyer.new(trusted_author, reply).recover

      expect(reply.reload.deleted_at).to be_nil
      expect(reviewable.reload).to be_ignored
    end

    it "allows an author to recover their immediately deleted topic" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      PostDestroyer.new(trusted_author, first_post).destroy

      expect(topic.reload.deleted_at).to be_present
      expect(Guardian.new(trusted_author).can_recover_topic?(topic)).to be_truthy

      PostDestroyer.new(trusted_author, first_post).recover

      expect(first_post.reload.deleted_at).to be_nil
      expect(topic.reload.deleted_at).to be_nil
    end

    it "does not allow an author to recover their post deleted by a moderator" do
      reply = create_post(topic: post.topic, user: trusted_author)

      PostDestroyer.new(moderator, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(reply.deleted_by_id).to eq(moderator.id)
      expect(Guardian.new(trusted_author).can_recover_post?(reply)).to be_falsey
    end

    it "does not allow a trusted author to recover another author's deleted reply" do
      reply = create_post(topic: post.topic, user: ordinary_author)

      PostDestroyer.new(moderator, reply).destroy

      expect(reply.reload.deleted_at).to be_present
      expect(Guardian.new(trusted_author).can_recover_post?(reply)).to be_falsey
    end

    it "revokes additional recovery permission when the group setting is cleared" do
      reply = create_post(topic: post.topic, user: trusted_author)

      PostDestroyer.new(trusted_author, reply).destroy

      SiteSetting.immediately_delete_own_posts_and_topics_allowed_groups = ""

      expect(reply.reload.deleted_at).to be_present
      expect(Guardian.new(trusted_author).can_recover_post?(reply)).to be_falsey
    end

    it "preserves ordinary delayed deletion for other authors" do
      reply = create_post(topic: post.topic, user: ordinary_author)

      PostDestroyer.new(ordinary_author, reply).destroy

      expect(reply.reload.deleted_at).to be_nil
      expect(reply.user_deleted?).to eq(true)
      expect(reply.raw).to eq(I18n.t("js.post.deleted_by_author_simple"))
    end

    it "does not grant permission to delete another author's reply" do
      reply = create_post(topic: post.topic, user: ordinary_author)
      guardian = Guardian.new(trusted_author)

      expect(guardian.can_delete_post?(reply)).to be_falsey
      expect(guardian.can_delete_all_posts_and_topics?).to be_falsey
    end

    it "aborts immediate topic withdrawal if another user replies after the eligibility check" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic
      original_raw = first_post.raw

      destroyer = PostDestroyer.new(trusted_author, first_post)

      expect(destroyer.immediate_author_withdrawal?).to eq(true)

      reply = nil

      allow(destroyer).to receive(:perform_delete).and_wrap_original do |original, *args, **kwargs|
        reply = create_post(topic: Topic.find(topic.id), user: ordinary_author)

        expect(Guardian.new(trusted_author).can_delete_topic?(Topic.find(topic.id))).to eq(false)

        original.call(*args, **kwargs)
      end

      destroyer.destroy

      expect(reply).to be_present
      expect(topic.reload).not_to be_trashed
      expect(first_post.reload).not_to be_trashed
      expect(first_post.raw).to eq(original_raw)
      expect(first_post.user_deleted?).to eq(false)
      expect(first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
      expect(reply.reload).not_to be_trashed
    end

    it "rejects a reply when immediate topic withdrawal wins after reply validation" do
      first_post = create_post(user: trusted_author)
      topic = first_post.topic

      creator =
        PostCreator.new(
          ordinary_author,
          topic_id: topic.id,
          raw: "This reply was submitted while the topic was being withdrawn.",
        )

      allow(creator).to receive(:valid?).and_wrap_original do |original|
        valid = original.call
        expect(valid).to eq(true)

        PostDestroyer.new(trusted_author, first_post).destroy

        expect(topic.reload).to be_trashed
        expect(first_post.reload).to be_trashed

        valid
      end

      creator.create

      expect(Post.with_deleted.where(topic_id: topic.id, user_id: ordinary_author.id)).not_to exist

      expect(creator.errors.full_messages).to include(I18n.t(:topic_not_found))
    end

    it "preserves the slow mode cooldown after immediate author withdrawal" do
      freeze_time

      topic = post.topic
      reply = create_post(topic: topic, user: trusted_author)

      topic.update!(slow_mode_seconds: 1.hour.to_i)

      expect(Guardian.new(trusted_author).affected_by_slow_mode?(topic)).to eq(true)

      PostDestroyer.new(trusted_author, reply).destroy

      expect(reply.reload).to be_trashed
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to eq("t")

      creator =
        PostCreator.new(
          trusted_author,
          topic_id: topic.id,
          raw: "This replacement reply must respect the slow mode cooldown.",
        )

      expect(creator.create).to be_blank
      expect(creator.errors.full_messages).to include(
        I18n.t(:slow_mode_enabled, time: RateLimiter.time_left(3600)),
      )
    end

    it "does not count moderator-deleted replies toward the slow mode cooldown" do
      freeze_time

      topic = post.topic
      reply = create_post(topic: topic, user: trusted_author)
      topic.update!(slow_mode_seconds: 1.hour.to_i)

      PostDestroyer.new(moderator, reply).destroy

      expect(reply.reload).to be_trashed
      expect(reply.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil

      creator =
        PostCreator.new(
          trusted_author,
          topic_id: topic.id,
          raw: "A reply after ordinary moderator deletion.",
        )

      expect(creator.create).to be_persisted
    end

    it "preserves restrictions on deleting topics containing other users' replies" do
      first_post = create_post(user: trusted_author)
      create_post(topic: first_post.topic, user: ordinary_author)

      expect(Guardian.new(trusted_author).can_delete_topic?(first_post.topic.reload)).to be_falsey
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
