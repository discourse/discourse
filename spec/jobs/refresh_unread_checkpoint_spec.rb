# frozen_string_literal: true

RSpec.describe Jobs::RefreshUnreadCheckpoint do
  fab!(:user)

  describe ".enqueue" do
    it "deduplicates separately for each user for ten minutes" do
      other_user = Fabricate(:user)

      3.times { described_class.enqueue(user.id) }
      described_class.enqueue(other_user.id)

      expect(described_class.jobs.map { |job| job["args"].first["user_id"] }).to contain_exactly(
        user.id,
        other_user.id,
      )
      expect(Discourse.redis.ttl("refresh_unread_checkpoint:#{user.id}")).to be_within(
        5.seconds,
      ).of(10.minutes.to_i)
    end

    it "does not queue or rebuild checkpoints in read-only mode" do
      Discourse.enable_readonly_mode(Discourse::USER_READONLY_MODE_KEY)

      described_class.enqueue(user.id)

      expect(described_class.jobs).to be_empty
      described_class.new.execute(user_id: user.id)
      expect(user.user_stat.reload.unread_checkpoint_refreshed_at).to be_nil
    ensure
      Discourse.disable_readonly_mode(Discourse::USER_READONLY_MODE_KEY)
    end

    it "skips enqueueing before the post-deploy barrier migration has run" do
      expect(DB.exec("DELETE FROM schema_migrations WHERE version = '20261230081144'")).to eq(1)

      described_class.enqueue(user.id)

      expect(described_class.jobs).to be_empty
    end
  end

  describe "#execute" do
    it "skips a duplicate job once the checkpoint has been rebuilt" do
      freeze_time
      described_class.new.execute(user_id: user.id)
      refreshed_at = user.user_stat.reload.unread_checkpoint_refreshed_at
      expect(refreshed_at).to eq_time(Time.current)

      freeze_time 15.minutes.from_now
      described_class.new.execute(user_id: user.id)

      expect(user.user_stat.reload.unread_checkpoint_refreshed_at).to eq_time(refreshed_at)
    end
  end
end
