# frozen_string_literal: true

class TestCachedCounting
  def self.clear!
    @data = nil
  end

  def self.data
    @data ||= {}
  end

  def self.write_cache!(key, count, date)
    data[key] = count
  end
end

RSpec.describe CachedCounting do
  it "is disabled by default in the test environment" do
    expect(CachedCounting.enabled?).to eq(false)
  end

  describe "backing implementation" do
    it "can correctly check for flush to db lock" do
      CachedCounting.clear_flush_to_db_lock!

      expect(CachedCounting.allowed_to_flush_to_db?).to eq(true)
      expect(CachedCounting.allowed_to_flush_to_db?).to eq(false)
      t = CachedCounting::DB_FLUSH_COOLDOWN_SECONDS
      # let expiry be between 2 seconds to allow for slow calls and so on
      expect(CachedCounting.flush_to_db_lock_ttl).to be_between(t - 2, t)

      CachedCounting.clear_flush_to_db_lock!
    end

    context "with a test counting class" do
      before do
        CachedCounting.reset
        TestCachedCounting.clear!
      end

      it "can dispatch counts to backing class" do
        CachedCounting.queue("a,a", TestCachedCounting)
        CachedCounting.queue("a,a", TestCachedCounting)
        CachedCounting.queue("b", TestCachedCounting)

        CachedCounting.flush_in_memory
        CachedCounting.flush_to_db

        expect(TestCachedCounting.data).to eq({ "a,a" => 2, "b" => 1 })
      end

      it "drops counts for a site that no longer exists" do
        Discourse.redis.without_namespace.hincrby(
          CachedCounting::COUNTER_REDIS_HASH,
          "TestCachedCounting,gone-site,#{Time.zone.now.strftime("%Y%m%d")},a",
          1,
        )
        CachedCounting.queue("b", TestCachedCounting)

        CachedCounting.flush_in_memory
        CachedCounting.flush_to_db

        expect(TestCachedCounting.data).to eq({ "b" => 1 })
      end
    end
  end

  describe "active record" do
    class RailsCacheCounter < ActiveRecord::Base
      include CachedCounting
      self.table_name = "posts"

      def self.cache_data
        @cache_data ||= {}
      end

      def self.clear_cache_data
        @cache_data = nil
      end

      def self.write_cache!(key, val, date)
        cache_data[[key, date]] = val
      end
    end

    before do
      RailsCacheCounter.clear_cache_data
      CachedCounting.reset
      CachedCounting.enable
    end

    after { CachedCounting.disable }

    it "can dispatch data via background thread" do
      freeze_time
      d1 = Time.now.utc.to_date

      RailsCacheCounter.perform_increment!("a,a", async: true)
      RailsCacheCounter.perform_increment!("b", async: true)
      20.times { RailsCacheCounter.perform_increment!("a,a", async: true) }

      freeze_time 2.days.from_now
      d2 = Time.now.utc.to_date

      RailsCacheCounter.perform_increment!("a,a", async: true)
      RailsCacheCounter.perform_increment!("d", async: true)

      CachedCounting.flush

      expected = { ["a,a", d1] => 21, ["b", d1] => 1, ["a,a", d2] => 1, ["d", d2] => 1 }

      expect(RailsCacheCounter.cache_data).to eq(expected)
    end

    it "stops the thread and flushes counts without dropping keys when stop_and_flush hits a deadline" do
      RailsCacheCounter.clear_cache_data
      freeze_time
      date = Time.now.utc.to_date

      RailsCacheCounter.perform_increment!("first", async: true)
      RailsCacheCounter.perform_increment!("second", async: true)

      expired_deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1
      expect(CachedCounting.stop_and_flush(deadline: expired_deadline)).to eq(false)

      CachedCounting.enable
      CachedCounting.clear_flush_to_db_lock!
      expect(CachedCounting.stop_and_flush).to eq(true)

      expect(RailsCacheCounter.cache_data).to eq({ ["first", date] => 1, ["second", date] => 1 })
    end

    it "restarts the worker for new counts immediately after quiesce and parent resume" do
      RailsCacheCounter.perform_increment!("warm", async: true)
      CachedCounting.flush
      RailsCacheCounter.clear_cache_data
      CachedCounting.clear_flush_to_db_lock!

      expect(CachedCounting.quiesce_for_fork).to eq(true)
      CachedCounting.resume_after_fork(forked: false)

      RailsCacheCounter.perform_increment!("after_resume", async: true)
      expect(CachedCounting.instance_variable_get(:@thread)&.alive?).to eq(true)

      CachedCounting.flush
      expect(RailsCacheCounter.cache_data.keys.map(&:first)).to eq(["after_resume"])
    end

    it "returns promptly from stop_and_flush(deadline:) when another process holds the db lock" do
      redis = Discourse.redis.without_namespace
      expire_time = DistributedMutex::LOCK_SCRIPT.eval(redis, ["flush_counters_to_db"], [60])

      begin
        CachedCounting.queue("locked_key", RailsCacheCounter)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 0.5
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        expect(CachedCounting.stop_and_flush(deadline:)).to eq(true)
        expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).to be < 1.0
      ensure
        DistributedMutex::UNLOCK_SCRIPT.eval(redis, ["flush_counters_to_db"], [expire_time.to_s])
      end
    end
  end
end
