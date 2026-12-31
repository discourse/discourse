# frozen_string_literal: true

RSpec.describe DiscourseAi::Translation::Progress do
  before do
    Discourse.redis.flushdb
    Discourse.cache.clear
    Jobs::RefreshAiTranslationProgress.jobs.clear
    SiteSetting.content_localization_supported_locales = "en|fr"
    SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
    SiteSetting.ai_translation_category_scope = "public"
  end

  describe ".fetch" do
    it "deduplicates polling requests independently for each cache entry" do
      2.times do
        described_class.fetch
        described_class.fetch_detail("post")
        described_class.fetch_detail("topic")
      end

      expect(
        Jobs::RefreshAiTranslationProgress.jobs.map { |job| job["args"].first["target_type"] },
      ).to contain_exactly(nil, "post", "topic")
    end

    it "returns stale results while a single refresh is queued" do
      previous = described_class.refresh
      expect(previous[:targets].map { |target| target[:target_type] }).to eq(
        %w[post topic category tag],
      )
      expect(described_class.fetch).to eq(previous)
      expect(Jobs::RefreshAiTranslationProgress.jobs).to be_empty

      freeze_time 3.hours.from_now do
        2.times { expect(described_class.fetch).to eq(previous) }
        expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
        described_class.refresh
        expect(described_class.fetch[:cached_at]).to eq(Time.now.utc.iso8601)
      end
    end

    it "invalidates progress when languages or category scope change" do
      described_class.refresh
      SiteSetting.content_localization_supported_locales = "en|de"
      expect(described_class.fetch[:status]).to eq("computing")

      described_class.refresh
      SiteSetting.ai_translation_category_scope = "include_strict"
      SiteSetting.ai_translation_categories = Fabricate(:category).id.to_s
      expect(described_class.fetch[:status]).to eq("computing")
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(2)
    end
  end

  describe ".refresh" do
    it "delays retries after a cold timeout and restores the database timeout" do
      original_timeout = DB.query_single("SHOW statement_timeout").first
      described_class.fetch_detail("post")
      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_details) do
        DB.exec("SELECT pg_sleep(1)")
      end

      stub_const(described_class, :STATEMENT_TIMEOUT_MS, 50) { described_class.refresh("post") }

      expect(DB.query_single("SHOW statement_timeout").first).to eq(original_timeout)
      2.times { expect(described_class.fetch_detail("post")[:status]).to eq("computing") }
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)

      guard = Discourse.redis.keys("discourse-ai:translation-progress:*:enqueued").sole
      expect(Discourse.redis.ttl(guard)).to be_within(2).of(2.minutes.to_i)
      Discourse.redis.expire(guard, 0)

      2.times { described_class.fetch_detail("post") }
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(2)
    end

    it "preserves the previous data on timeout" do
      previous = described_class.refresh
      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_summary).and_raise(
        ActiveRecord::QueryCanceled,
      )

      freeze_time 3.hours.from_now do
        described_class.refresh
        expect(described_class.fetch).to eq(previous)
        expect(Jobs::RefreshAiTranslationProgress.jobs).to be_empty
      end
    end

    it "computes the detail only once for concurrent refreshes" do
      barrier = Concurrent::CyclicBarrier.new(2)
      queries =
        track_sql_queries do
          workers =
            2.times.map do
              Thread.new do
                raise "Workers did not start" unless barrier.wait(5)
                described_class.refresh("post")
              end
            end
          expect(workers.map(&:value).uniq.size).to eq(1)
        end
      expect(queries.grep(/post_localizations/).size).to eq(1)
    end

    it "paces in-flight guards by observed cost and hides duration_ms from responses" do
      described_class.refresh
      expect(described_class.fetch[:duration_ms]).to be_nil

      freeze_time 3.hours.from_now do
        described_class.fetch
        guard = Discourse.redis.keys("*:enqueued").sole
        # stubbed candidates complete in milliseconds; the default applies
        expect(Discourse.redis.ttl(guard)).to be_within(2).of(
          described_class::ENQUEUE_GUARD_TTL.to_i,
        )

        cache_key = guard.delete_suffix(":enqueued")
        payload = Discourse.cache.read(cache_key)
        expect(payload[:duration_ms]).to be_a(Numeric)
        payload[:duration_ms] = 5_000_000
        Discourse.cache.write(cache_key, payload, expires_in: described_class::CACHE_TTL)
        Discourse.redis.del(guard)

        described_class.fetch
        expect(Discourse.redis.ttl(guard)).to be_within(2).of(
          described_class::MAX_ENQUEUE_GUARD_TTL.to_i,
        )
      end
    end

    it "escalates backoff across timeouts, skips queued duplicates, and resets on success" do
      calls = 0
      raising = true
      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_details) do
        calls += 1
        raise ActiveRecord::QueryCanceled if raising
        { target_type: "post", locales: [] }
      end

      ladder = []
      3.times do
        described_class.refresh("post")
        gate = Discourse.redis.keys("*:enqueued").sole
        expect(Discourse.redis.get(gate)).to eq("c")
        backoff = Discourse.redis.keys("*:timeout_backoff").sole
        ladder << Discourse.redis.get(backoff).to_i
        expect(Discourse.redis.ttl(gate)).to be_within(2).of(ladder.last)
        Discourse.redis.del(gate)
      end
      expect(ladder).to eq([120, 480, 1_800])

      # a duplicate that arrives during backoff does not re-run the scan
      key = Discourse.redis.keys("*:timeout_backoff").sole.delete_suffix(":timeout_backoff")
      Discourse.redis.set("#{key}:enqueued", "c", ex: 60)
      described_class.refresh("post")
      expect(calls).to eq(3)

      # the post-backoff retry computes again and clears the escalation state
      raising = false
      Discourse.redis.del("#{key}:enqueued")
      described_class.refresh("post")
      expect(calls).to eq(4)
      expect(Discourse.redis.keys("*:enqueued")).to be_empty
      expect(Discourse.redis.keys("*:timeout_backoff")).to be_empty
      expect(described_class.fetch_detail("post")[:status]).to eq("ready")
    end

    it "keeps serving the last known results while degraded, on extended retention" do
      previous = described_class.refresh
      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_summary).and_raise(
        ActiveRecord::QueryCanceled,
      )

      freeze_time(3.hours.from_now) { described_class.refresh }

      stored =
        Discourse
          .redis
          .keys("*translation-progress:v3:overview:*")
          .reject { |k| k.match?(/:(enqueued|timeout_backoff|lock)$/) }
          .sole
      expect(Discourse.redis.ttl(stored)).to be_within(5).of(
        described_class::DEGRADED_CACHE_TTL.to_i,
      )

      freeze_time((described_class::CACHE_TTL + 1.day).from_now) do
        expect(described_class.fetch).to eq(previous)
      end
    end
  end
end
