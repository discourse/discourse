# frozen_string_literal: true

describe DiscourseAi::Translation::Progress do
  before do
    Discourse.redis.flushdb
    Discourse.cache.clear
    Jobs::RefreshAiTranslationProgress.jobs.clear

    SiteSetting.content_localization_supported_locales = "en|fr"
    SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
    SiteSetting.ai_translation_category_scope = "public"

    allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_summary).and_return(
      {
        target_type: "post",
        total_count: 10,
        translated_count: 4,
        needs_language_detection_count: 2,
      },
    )
    allow(DiscourseAi::Translation::TopicCandidates).to receive(:progress_summary).and_return(
      {
        target_type: "topic",
        total_count: 8,
        translated_count: 3,
        needs_language_detection_count: 1,
      },
    )
    allow(DiscourseAi::Translation::CategoryCandidates).to receive(:progress_summary).and_return(
      {
        target_type: "category",
        total_count: 5,
        translated_count: 5,
        needs_language_detection_count: 0,
      },
    )
    allow(DiscourseAi::Translation::TagCandidates).to receive(:progress_summary).and_return(
      {
        target_type: "tag",
        total_count: 7,
        translated_count: 2,
        needs_language_detection_count: 1,
      },
    )

    [
      DiscourseAi::Translation::PostCandidates,
      DiscourseAi::Translation::TopicCandidates,
      DiscourseAi::Translation::CategoryCandidates,
      DiscourseAi::Translation::TagCandidates,
    ].each do |candidate_class|
      target_type = candidate_class.name.demodulize.delete_suffix("Candidates").underscore
      denominator_key = target_type == "tag" ? :total_count : :eligible_count
      allow(candidate_class).to receive(:progress_details).and_return(
        {
          target_type:,
          locales: [
            { :locale => "en", :translated_count => 3, :pending_count => 2, denominator_key => 5 },
          ],
        },
      )
    end
  end

  describe ".fetch" do
    it "returns a computing status and enqueues one deduped refresh job on cold cache miss" do
      first_result = described_class.fetch
      second_result = described_class.fetch

      expect(first_result).to eq({ status: "computing", cached_at: nil, targets: [] })
      expect(second_result).to eq(first_result)
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
      expect(Jobs::RefreshAiTranslationProgress.jobs.first["args"].first).not_to have_key(
        "target_type",
      )
      expect(DiscourseAi::Translation::PostCandidates).not_to have_received(:progress_summary)
      expect(DiscourseAi::Translation::TopicCandidates).not_to have_received(:progress_summary)
      expect(DiscourseAi::Translation::CategoryCandidates).not_to have_received(:progress_summary)
      expect(DiscourseAi::Translation::TagCandidates).not_to have_received(:progress_summary)
    end

    it "returns the cached overview without querying or enqueueing while fresh" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      refreshed = freeze_time(cached_at) { described_class.refresh_overview }

      result = freeze_time(cached_at + 1.hour) { described_class.fetch }

      expect(result).to eq(refreshed)
      expect(result[:status]).to eq("ready")
      expect(result[:cached_at]).to eq(cached_at.utc.iso8601)
      expect(result[:targets].map { |target| target[:target_type] }).to eq(
        %w[post topic category tag],
      )
      expect(Jobs::RefreshAiTranslationProgress.jobs).to be_empty
      expect(DiscourseAi::Translation::PostCandidates).to have_received(:progress_summary).once
    end

    it "serves stale cached data immediately and enqueues a background refresh" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      refreshed = freeze_time(cached_at) { described_class.refresh_overview }

      result =
        freeze_time(cached_at + described_class::STALE_AFTER + 5.minutes) { described_class.fetch }

      expect(result).to eq(refreshed)
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
      expect(DiscourseAi::Translation::PostCandidates).to have_received(:progress_summary).once
    end

    it "uses relevant site settings in the cache key" do
      described_class.refresh_overview
      expect(described_class.fetch[:status]).to eq("ready")

      SiteSetting.content_localization_supported_locales = "en|de"
      expect(described_class.fetch).to eq({ status: "computing", cached_at: nil, targets: [] })
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
    end

    it "uses the configured category scope in the cache key" do
      category = Fabricate(:category)
      described_class.refresh_overview
      expect(described_class.fetch[:status]).to eq("ready")

      SiteSetting.ai_translation_category_scope = "include_strict"
      SiteSetting.ai_translation_categories = category.id.to_s
      expect(described_class.fetch).to eq({ status: "computing", cached_at: nil, targets: [] })
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
    end
  end

  describe ".fetch_detail" do
    it "returns a computing status and enqueues one deduped detail refresh job on cold miss" do
      first_result = described_class.fetch_detail("post")
      second_result = described_class.fetch_detail("post")

      expect(first_result).to eq(
        { status: "computing", cached_at: nil, target_type: "post", locales: [] },
      )
      expect(second_result).to eq(first_result)
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
      expect(Jobs::RefreshAiTranslationProgress.jobs.first["args"].first["target_type"]).to eq(
        "post",
      )
      expect(DiscourseAi::Translation::PostCandidates).not_to have_received(:progress_details)
    end

    it "returns cached target details independently without querying while fresh" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      post_detail = freeze_time(cached_at) { described_class.refresh_detail("post") }
      topic_detail = freeze_time(cached_at + 1.hour) { described_class.refresh_detail("topic") }

      expect(freeze_time(cached_at + 1.hour) { described_class.fetch_detail("post") }).to eq(
        post_detail,
      )
      expect(freeze_time(cached_at + 1.hour) { described_class.fetch_detail("topic") }).to eq(
        topic_detail,
      )
      expect(post_detail[:status]).to eq("ready")
      expect(post_detail[:cached_at]).to eq(cached_at.utc.iso8601)
      expect(topic_detail[:cached_at]).to eq((cached_at + 1.hour).utc.iso8601)
      expect(Jobs::RefreshAiTranslationProgress.jobs).to be_empty
      expect(DiscourseAi::Translation::CategoryCandidates).not_to have_received(:progress_details)
      expect(DiscourseAi::Translation::TagCandidates).not_to have_received(:progress_details)
    end

    it "serves stale cached detail immediately and enqueues a background refresh" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      refreshed = freeze_time(cached_at) { described_class.refresh_detail("post") }

      result =
        freeze_time(cached_at + described_class::STALE_AFTER + 5.minutes) do
          described_class.fetch_detail("post")
        end

      expect(result).to eq(refreshed)
      expect(Jobs::RefreshAiTranslationProgress.jobs.size).to eq(1)
      expect(Jobs::RefreshAiTranslationProgress.jobs.first["args"].first["target_type"]).to eq(
        "post",
      )
    end

    it "rejects unsupported target types" do
      expect { described_class.fetch_detail("user") }.to raise_error(ArgumentError)
    end
  end

  describe ".refresh_overview" do
    it "writes the overview payload to cache with a v3 key and 24-hour TTL" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      cache = Discourse.cache
      allow(cache).to receive(:write).and_call_original

      payload = freeze_time(cached_at) { described_class.refresh_overview }

      expect(cache).to have_received(:write).with(
        a_string_starting_with("discourse-ai:translation-progress-overview:v3:"),
        payload,
        expires_in: 24.hours,
      )
      expect(described_class::CACHE_TTL).to eq(24.hours)
    end

    it "preserves the previous cached overview when a query times out" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      previous = freeze_time(cached_at) { described_class.refresh_overview }
      original_timeout = DB.query_single("SHOW statement_timeout").first

      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_summary) do
        DB.exec("SELECT pg_sleep(1)")
      end

      result =
        stub_const(described_class, :STATEMENT_TIMEOUT_MS, 50) do
          described_class.refresh_overview(force: true)
        end

      expect(result).to eq(previous)
      expect(described_class.fetch).to eq(previous)
      expect(DB.query_single("SHOW statement_timeout").first).to eq(original_timeout)
    end
  end

  describe ".refresh_detail" do
    it "writes the detail payload to cache with a v3 key and 24-hour TTL" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      cache = Discourse.cache
      allow(cache).to receive(:write).and_call_original

      payload = freeze_time(cached_at) { described_class.refresh_detail("post") }

      expect(cache).to have_received(:write).with(
        a_string_starting_with("discourse-ai:translation-progress-detail:v3:post:"),
        payload,
        expires_in: 24.hours,
      )
      expect(described_class::DETAIL_CACHE_TTL).to eq(24.hours)
    end

    it "runs one query when concurrent refreshes target the same cache key" do
      query_started = Queue.new
      release_queries = Queue.new
      call_count = 0

      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_details) do
        call_count += 1
        query_started << true
        release_queries.pop
        { target_type: "post", locales: [] }
      end

      first_refresh = Thread.new { described_class.refresh_detail("post") }
      query_started.pop
      second_refresh = Thread.new { described_class.refresh_detail("post") }

      sleep 0.05
      2.times { release_queries << true }
      results = [first_refresh.value, second_refresh.value]

      expect(call_count).to eq(1)
      expect(results.uniq.length).to eq(1)
    end

    it "preserves the previous cached detail when a query times out" do
      cached_at = Time.zone.parse("2026-07-23 09:00:00 UTC")
      previous = freeze_time(cached_at) { described_class.refresh_detail("post") }

      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_details) do
        DB.exec("SELECT pg_sleep(1)")
      end

      result =
        stub_const(described_class, :STATEMENT_TIMEOUT_MS, 50) do
          described_class.refresh_detail("post", force: true)
        end

      expect(result).to eq(previous)
      expect(described_class.fetch_detail("post")).to eq(previous)
    end

    it "rejects unsupported target types" do
      expect { described_class.refresh_detail("user") }.to raise_error(ArgumentError)
    end
  end

  describe ".refresh_all" do
    it "refreshes overview and all target details, isolating per-target failures" do
      previous_post_detail = described_class.refresh_detail("post")
      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_details).and_raise(
        StandardError,
        "boom",
      )

      described_class.refresh_all

      expect(described_class.fetch[:status]).to eq("ready")
      expect(described_class.fetch_detail("post")).to eq(previous_post_detail)
      expect(described_class.fetch_detail("topic")[:status]).to eq("ready")
      expect(described_class.fetch_detail("category")[:status]).to eq("ready")
      expect(described_class.fetch_detail("tag")[:status]).to eq("ready")
    end

    it "marks the slow refresh cadence so warm-period ticks can pace themselves" do
      expect(described_class.slow_refresh_due?).to eq(true)

      described_class.refresh_all

      expect(described_class.slow_refresh_due?).to eq(false)
      now = Time.now
      freeze_time(now + described_class::SLOW_REFRESH_INTERVAL - 1.minute) do
        expect(described_class.slow_refresh_due?).to eq(false)
      end
      freeze_time(now + described_class::SLOW_REFRESH_INTERVAL + 1.minute) do
        expect(described_class.slow_refresh_due?).to eq(true)
      end
    end
  end

  describe "interest stamps" do
    it "notes hot and warm interest on view" do
      expect(described_class.viewed_recently?).to eq(false)
      expect(described_class.interest_recent?).to eq(false)

      described_class.note_viewed

      expect(described_class.viewed_recently?).to eq(true)
      expect(described_class.interest_recent?).to eq(true)
    end

    it "interest outlives the hot stamp" do
      described_class.note_viewed
      expect(Discourse.redis.ttl(DiscourseAi::Translation::Progress.send(:interest_key))).to be >
        described_class::VIEW_TTL
    end
  end
end
