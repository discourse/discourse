# frozen_string_literal: true

RSpec.describe PostTiming do
  fab!(:post)

  it { is_expected.to validate_presence_of :post_number }
  it { is_expected.to validate_presence_of :msecs }

  describe "pretend_read" do
    fab!(:p1, :post)
    fab!(:p2) { Fabricate(:post, topic: p1.topic, user: p1.user) }
    fab!(:p3) { Fabricate(:post, topic: p1.topic, user: p1.user) }

    let :topic_id do
      p1.topic_id
    end

    it "works correctly" do
      PostTiming.create!(topic_id:, user_id: 1, post_number: 1, msecs: 0)
      PostTiming.create!(topic_id:, user_id: 2, post_number: 1, msecs: 0)
      PostTiming.create!(topic_id:, user_id: 2, post_number: 2, msecs: 0)
      PostTiming.create!(topic_id:, user_id: 3, post_number: 1, msecs: 0)
      PostTiming.create!(topic_id:, user_id: 3, post_number: 2, msecs: 0)
      PostTiming.create!(topic_id:, user_id: 3, post_number: 3, msecs: 0)

      TopicUser.create!(topic_id:, user_id: 1, last_read_post_number: 1)
      TopicUser.create!(topic_id:, user_id: 2, last_read_post_number: 2)
      TopicUser.create!(topic_id:, user_id: 3, last_read_post_number: 3)

      PostTiming.pretend_read(topic_id, 2, 3)

      expect(PostTiming.where(topic_id: topic_id, user_id: 1, post_number: 3).count).to eq(0)
      expect(PostTiming.where(topic_id: topic_id, user_id: 2, post_number: 3).count).to eq(1)
      expect(PostTiming.where(topic_id: topic_id, user_id: 3, post_number: 3).count).to eq(1)

      tu = TopicUser.find_by(topic_id: topic_id, user_id: 1)
      expect(tu.last_read_post_number).to eq(1)

      tu = TopicUser.find_by(topic_id: topic_id, user_id: 2)
      expect(tu.last_read_post_number).to eq(3)

      tu = TopicUser.find_by(topic_id: topic_id, user_id: 3)
      expect(tu.last_read_post_number).to eq(3)
    end
  end

  describe "safeguard" do
    it "doesn't store timings that are larger than the account lifetime" do
      user = Fabricate(:user, created_at: 3.minutes.ago)

      PostTiming.process_timings(user, post.topic_id, 1, [[post.post_number, 123]])
      msecs = PostTiming.where(post_number: post.post_number, user_id: user.id).pluck(:msecs)[0]
      expect(msecs).to eq(123)

      PostTiming.process_timings(
        user,
        post.topic_id,
        1,
        [[post.post_number, 10.minutes.to_i * 1000]],
      )
      msecs = PostTiming.where(post_number: post.post_number, user_id: user.id).pluck(:msecs)[0]
      expect(msecs).to eq(123 + PostTiming::MAX_READ_TIME_PER_BATCH)
    end
  end

  describe "process_timings" do
    # integration tests

    it "processes timings correctly" do
      PostActionNotifier.enable

      (2..5).each { |i| Fabricate(:post, topic: post.topic, post_number: i) }
      user2 = Fabricate(:coding_horror, created_at: 1.day.ago)
      Topic.reset_highest(post.topic.id)

      PostActionCreator.like(user2, post)

      expect(post.user.unread_notifications).to eq(1)

      PostTiming.process_timings(post.user, post.topic_id, 1, [[post.post_number, 100]])

      post.user.reload
      expect(post.user.unread_notifications).to eq(0)

      PostTiming.process_timings(post.user, post.topic_id, 1, [[post.post_number, 1.day]])

      user_visit = post.user.user_visits.order("id DESC").first
      expect(user_visit.posts_read).to eq(1)

      # Skip to bottom
      PostTiming.process_timings(post.user, post.topic_id, 1, [[5, 100]])
      expect(user_visit.reload.posts_read).to eq(2)

      # Scroll up
      PostTiming.process_timings(post.user, post.topic_id, 1, [[4, 100]])
      expect(user_visit.reload.posts_read).to eq(3)
      PostTiming.process_timings(post.user, post.topic_id, 1, [[2, 100], [3, 100]])
      expect(user_visit.reload.posts_read).to eq(5)
    end

    it "does not count private message posts read" do
      pm = Fabricate(:private_message_topic, user: Fabricate(:admin))
      user1, user2 = pm.topic_allowed_users.map(&:user)

      (1..3).each { |i| Fabricate(:post, topic: pm, user: user1) }

      PostTiming.process_timings(user2, pm.id, 10, [[1, 100]])
      user_visit = user2.user_visits.last
      expect(user_visit.posts_read).to eq(0)

      PostTiming.process_timings(user2, pm.id, 10, [[2, 100], [3, 100]])
      expect(user_visit.reload.posts_read).to eq(0)
    end

    it "drops out-of-range and duplicate post numbers and clamps negative durations" do
      user = Fabricate(:user, created_at: 1.day.ago)
      topic = post.topic
      (2..3).each { |post_number| Fabricate(:post, topic:, post_number:) }
      topic.update_column(:highest_post_number, 3)

      PostTiming.process_timings(
        user,
        topic.id,
        1,
        [[1, 100], [1, 200], [2, -50], [9, 400], [0, 500]],
      )

      expect(PostTiming.where(topic:, user:).order(:post_number).pluck(:post_number, :msecs)).to eq(
        [[1, 100], [2, 0]],
      )
      expect(user.user_visits.order(:id).last.posts_read).to eq(2)
    end

    it "records a batch of new timings once per post with bulk timing and stat updates" do
      freeze_time
      (2..10).each { |post_number| Fabricate(:post, topic: post.topic, post_number:) }
      Topic.reset_highest(post.topic.id)
      reader = Fabricate(:coding_horror)
      reads_before = Post.where(topic_id: post.topic_id).pluck(:post_number, :reads).to_h

      PostTiming.process_timings(reader, post.topic_id, 1, [[1, 100]])

      small_new_queries =
        track_sql_queries do
          PostTiming.process_timings(reader, post.topic_id, 1, [[1, 100], [2, 100], [3, 100]])
        end

      larger_new_queries =
        track_sql_queries do
          PostTiming.process_timings(
            reader,
            post.topic_id,
            1,
            (3..10).map { |post_number| [post_number, 100] },
          )
        end

      existing_small_queries =
        track_sql_queries do
          PostTiming.process_timings(reader, post.topic_id, 1, [[1, 100], [2, 100]])
        end

      existing_larger_queries =
        track_sql_queries do
          PostTiming.process_timings(
            reader,
            post.topic_id,
            1,
            (1..10).map { |post_number| [post_number, 100] },
          )
        end

      expect(Post.where(topic_id: post.topic_id).pluck(:post_number, :reads).to_h).to eq(
        reads_before.transform_values { |reads| reads + 1 },
      )
      expect(reader.user_stat.reload.posts_read_count).to eq(10)
      expect(reader.user_visits.order(:id).last.posts_read).to eq(10)
      expect(larger_new_queries.size - small_new_queries.size).to eq(5)
      expect(existing_larger_queries.size).to eq(existing_small_queries.size)
    end

    it "does not double-count posts_read_count when UserStat.update_view_counts runs during post read updates" do
      topic = post.topic
      (2..3).each { |post_number| Fabricate(:post, topic:, post_number:) }
      Topic.reset_highest(topic.id)
      reader = Fabricate(:coding_horror, last_seen_at: 5.minutes.ago)
      reconciled = false

      callback =
        lambda do |_name, _start, _finish, _id, payload|
          if !reconciled && payload[:sql].include?('UPDATE "posts" SET reads = reads + 1')
            reconciled = true
            UserStat.update_view_counts(1.hour.ago)
          end
        end

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        PostTiming.process_timings(reader, topic.id, 1, [[1, 100], [2, 100], [3, 100]])
      end

      expect(reconciled).to eq(true)
      expect(reader.user_stat.reload.posts_read_count).to eq(3)
    end

    it "does not increment reads on soft-deleted posts" do
      topic = post.topic
      deleted_post = Fabricate(:post, topic: topic, post_number: 2)
      deleted_post.trash!(Fabricate(:admin))
      topic.update_column(:highest_post_number, 2)
      reader = Fabricate(:coding_horror)

      expect { PostTiming.process_timings(reader, topic.id, 1, [[1, 100], [2, 100]]) }.to change {
        post.reload.reads
      }.by(1)

      expect(deleted_post.reload.reads).to eq(0)
      expect(PostTiming.where(topic: topic, user: reader).count).to eq(2)
    end
  end

  describe "recording" do
    let(:topic) { post.topic }
    let(:coding_horror) { Fabricate(:coding_horror) }
    let(:timing_attrs) do
      {
        msecs: 1234,
        topic_id: post.topic_id,
        user_id: coding_horror.id,
        post_number: post.post_number,
      }
    end

    it "adds a view to the post" do
      expect {
        PostTiming.record_timing(timing_attrs)
        post.reload
      }.to change(post, :reads).by(1)
    end

    it "doesn't update the posts read count if the topic is a PM" do
      pm = Fabricate(:private_message_post).topic

      PostTiming.record_timing(timing_attrs.merge(topic_id: pm.id))

      expect(coding_horror.user_stat.posts_read_count).to eq(0)
    end

    describe "multiple calls" do
      it "correctly works" do
        PostTiming.record_timing(timing_attrs)
        PostTiming.record_timing(timing_attrs)
        timing =
          PostTiming.find_by(
            topic_id: post.topic_id,
            user_id: coding_horror.id,
            post_number: post.post_number,
          )

        expect(timing).to be_present
        expect(timing.msecs).to eq(2468)

        expect(coding_horror.user_stat.posts_read_count).to eq(1)
      end
    end
  end

  describe "decrementing posts read count when destroying post timings" do
    let(:initial_read_count) { 0 }
    let(:post) { Fabricate(:post, reads: initial_read_count) }

    before { PostTiming.process_timings(post.user, post.topic_id, 1, [[post.post_number, 100]]) }

    it "#destroy_last_for decrements the reads count for a post" do
      PostTiming.destroy_last_for(post.user, topic_id: post.topic_id)

      expect(post.reload.reads).to eq initial_read_count
    end

    it "#destroy_for decrements the reads count for a post" do
      PostTiming.destroy_for(post.user, [post.topic_id])

      expect(post.reload.reads).to eq initial_read_count
    end
  end

  describe ".destroy_last_for" do
    it "does not decrement reads when the user had no timing on the last post" do
      post = Fabricate(:post, reads: 5)

      expect {
        PostTiming.destroy_last_for(Fabricate(:user), topic_id: post.topic_id)
      }.not_to change { post.reload.reads }
    end

    it "makes a historical topic unread again without discarding the checkpoint" do
      user = Fabricate(:user)
      topic = Fabricate(:topic, highest_post_number: 2, updated_at: 2.years.ago)
      Fabricate(:topic_user_tracking, user:, topic:, last_read_post_number: 2)
      UserStat.refresh_unread_checkpoint(user.id)

      PostTiming.destroy_last_for(user, topic:)

      expect(TopicQuery.new(user).list_unread.topics).to eq([topic])
      expect(user.user_stat.reload.unread_checkpoint_at).to be_present
    end

    it "updates first unread for a user correctly when topic is a pm" do
      post = Fabricate(:private_message_post)
      post.topic.update!(updated_at: 10.minutes.ago)
      PostTiming.process_timings(post.user, post.topic_id, 1, [[post.post_number, 100]])

      PostTiming.destroy_last_for(post.user, topic_id: post.topic_id)

      expect(post.user.user_stat.reload.first_unread_pm_at).to eq_time(post.topic.updated_at)
    end

    it "updates first unread for a user correctly when topic is a group pm" do
      topic = Fabricate(:private_message_topic)
      post = Fabricate(:post, topic:)
      topic.update!(updated_at: 10.minutes.ago)
      user = Fabricate(:user)
      group = Fabricate(:group)
      group.add(user)
      topic.allowed_groups << group
      PostTiming.process_timings(user, topic.id, 1, [[post.post_number, 100]])

      PostTiming.destroy_last_for(user, topic_id: topic.id)

      expect(GroupUser.find_by(user: user, group: group).first_unread_pm_at).to eq_time(
        post.topic.updated_at,
      )
    end
  end

  describe ".destroy_for" do
    it "decrements reads only for removed timings across topics" do
      user = Fabricate(:user)
      read_post = Fabricate(:post, topic: post.topic, reads: 0)
      other_topic_post = Fabricate(:post, reads: 0)
      post.update!(reads: 2)

      [read_post, other_topic_post].each do |timed_post|
        PostTiming.record_timing(
          user_id: user.id,
          topic_id: timed_post.topic_id,
          post_number: timed_post.post_number,
          msecs: 100,
        )
      end

      topic_ids = [post.topic_id, other_topic_post.topic_id]
      PostTiming.destroy_for(user.id, topic_ids)

      expect([post.reload.reads, read_post.reload.reads, other_topic_post.reload.reads]).to eq(
        [2, 0, 0],
      )
      expect(PostTiming.where(user_id: user.id, topic_id: topic_ids)).to be_empty

      expect { PostTiming.destroy_for(user.id, topic_ids) }.not_to change {
        [post.reload.reads, read_post.reload.reads, other_topic_post.reload.reads]
      }
    end

    it "updates first unread for a user correctly when topic is a pm" do
      post = Fabricate(:private_message_post)
      post.topic.update!(updated_at: 10.minutes.ago)
      PostTiming.process_timings(post.user, post.topic_id, 1, [[post.post_number, 100]])

      PostTiming.destroy_for(post.user.id, [post.topic_id])

      expect(post.user.user_stat.reload.first_unread_pm_at).to eq_time(post.topic.updated_at)
    end

    it "updates first unread for a user correctly when topic is a group pm" do
      topic = Fabricate(:private_message_topic)
      post = Fabricate(:post, topic:)
      topic.update!(updated_at: 10.minutes.ago)
      user = Fabricate(:user)
      group = Fabricate(:group)
      group.add(user)
      topic.allowed_groups << group
      PostTiming.process_timings(user, topic.id, 1, [[post.post_number, 100]])

      PostTiming.destroy_for(user.id, [topic.id])

      expect(GroupUser.find_by(user:, group:).first_unread_pm_at).to eq_time(topic.updated_at)
    end
  end
end
