# frozen_string_literal: true

RSpec.describe TopicTimestampChanger do
  describe "#change!" do
    let(:old_timestamp) { Time.zone.now }
    let(:topic) { Fabricate(:topic, created_at: old_timestamp) }
    let!(:p1) { Fabricate(:post, topic: topic, created_at: old_timestamp) }
    let!(:p2) { Fabricate(:post, topic: topic, created_at: old_timestamp + 1.day) }

    context "when new timestamp is in the future" do
      let(:new_timestamp) { old_timestamp + 2.days }

      it "raises the expected error" do
        expect {
          TopicTimestampChanger.new(topic: topic, timestamp: new_timestamp.to_f).change!
        }.to raise_error(TopicTimestampChanger::InvalidTimestampError)
      end
    end

    context "when new timestamp is in the past" do
      let(:new_timestamp) { old_timestamp - 2.days }

      it "changes the timestamp of the topic and opening post" do
        freeze_time
        TopicTimestampChanger.new(topic: topic, timestamp: new_timestamp.to_f).change!

        topic.reload
        p1.reload
        p2.reload
        last_post_created_at = p2.created_at

        expect(topic.created_at).to eq_time(new_timestamp)
        expect(topic.updated_at).to eq_time(new_timestamp)
        expect(topic.bumped_at).to eq_time(last_post_created_at)
        expect(topic.last_posted_at).to eq_time(last_post_created_at)

        expect(p1.created_at).to eq_time(new_timestamp)
        expect(p1.updated_at).to eq_time(new_timestamp)

        expect(p2.created_at).to eq_time(new_timestamp + 1.day)
        expect(p2.updated_at).to eq_time(new_timestamp + 1.day)
      end

      context "when posts have timestamps in the future" do
        it "sets the new timestamp as the default" do
          new_timestamp = freeze_time

          p3 = Fabricate(:post, topic: topic, created_at: new_timestamp + 3.days)
          TopicTimestampChanger.new(topic: topic, timestamp: new_timestamp.to_f).change!

          p3.reload

          expect(p3.created_at).to eq_time(new_timestamp)
          expect(p3.updated_at).to eq_time(new_timestamp)
        end
      end
    end

    it "invalidates unread checkpoints for affected tracked readers when backdating" do
      freeze_time
      unread_reader = Fabricate(:user)
      caught_up_reader = Fabricate(:user)
      regular_reader = Fabricate(:user)

      Fabricate(:topic_user_tracking, user: unread_reader, topic:, last_read_post_number: 1)
      Fabricate(:topic_user_tracking, user: caught_up_reader, topic:, last_read_post_number: 2)
      Fabricate(:topic_user_regular, user: regular_reader, topic:, last_read_post_number: 1)

      [unread_reader, caught_up_reader, regular_reader].each do |reader|
        UserStat.refresh_unread_checkpoint(reader.id)
      end

      TopicTimestampChanger.new(topic:, timestamp: 2.days.ago.to_f).change!
      expect(unread_reader.user_stat.reload.unread_checkpoint_at).to be_present

      new_timestamp = 2.years.ago
      TopicTimestampChanger.new(topic:, timestamp: new_timestamp.to_f).change!

      expect(topic.reload.updated_at).to eq_time(new_timestamp)
      expect(unread_reader.user_stat.reload.unread_checkpoint_at).to be_nil
      expect(caught_up_reader.user_stat.reload.unread_checkpoint_at).to be_present
      expect(regular_reader.user_stat.reload.unread_checkpoint_at).to be_present
      expect(TopicQuery.new(unread_reader).list_unread.topics).to eq([topic])
    end

    it "deletes the stats cache" do
      Discourse.redis.set About.stats_cache_key, "X"

      TopicTimestampChanger.new(topic: topic, timestamp: Time.zone.now.to_f).change!

      expect(Discourse.redis.get(About.stats_cache_key)).to eq(nil)
    end
  end
end
