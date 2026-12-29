# frozen_string_literal: true

module DiscourseAi
  module Translation
    class Progress
      CACHE_TTL = 24.hours
      DEGRADED_CACHE_TTL = 7.days
      STALE_AFTER = 2.hours
      ENQUEUE_GUARD_TTL = 5.minutes
      MAX_ENQUEUE_GUARD_TTL = 10.minutes
      GUARD_PACING_MULTIPLIER = 5
      TIMEOUT_COOLDOWN = 2.minutes
      MAX_TIMEOUT_COOLDOWN = 30.minutes
      STATEMENT_TIMEOUT_MS = 30_000
      TARGET_CLASSES = {
        "post" => PostCandidates,
        "topic" => TopicCandidates,
        "category" => CategoryCandidates,
        "tag" => TagCandidates,
      }.freeze

      def self.supported_target?(target_type)
        TARGET_CLASSES.key?(target_type)
      end

      def self.fetch
        fetch_cached(nil, targets: [])
      end

      def self.fetch_detail(target_type)
        raise ArgumentError, target_type unless supported_target?(target_type)

        fetch_cached(target_type, target_type:, locales: [])
      end

      def self.fetch_cached(target_type, empty)
        key = cache_key(target_type)
        cached = Discourse.cache.read(key)
        enqueue_refresh(key, target_type, cached) unless fresh?(cached)
        return cached.except(:duration_ms) if cached

        empty.merge(status: "computing", cached_at: nil)
      end

      def self.refresh(target_type = nil)
        key = cache_key(target_type)
        gate = "#{key}:enqueued"
        backoff = "#{key}:timeout_backoff"

        DistributedMutex.synchronize("#{key}:lock", validity: 5.minutes) do
          # Jobs already queued when a timeout began must not re-run the scan;
          # the timeout path replaces the enqueue gate with the "c" marker.
          next Discourse.cache.read(key)&.except(:duration_ms) if Discourse.redis.get(gate) == "c"

          cached = Discourse.cache.read(key)
          unless fresh?(cached)
            started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            payload = compute(target_type)
            duration_ms =
              ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1_000).round
            cached = payload.merge(status: "ready", cached_at: Time.now.utc.iso8601, duration_ms:)
            Discourse.cache.write(key, cached, expires_in: CACHE_TTL)
          end

          Discourse.redis.del(gate, backoff)
          cached&.except(:duration_ms)
        rescue ActiveRecord::QueryCanceled, PG::QueryCanceled => e
          Discourse.warn_exception(
            e,
            message: "Timed out computing AI translation progress for #{target_type || "overview"}",
          )

          previous = Discourse.redis.get(backoff).to_i
          cooldown =
            if previous.zero?
              TIMEOUT_COOLDOWN.to_i
            else
              [previous * 4, MAX_TIMEOUT_COOLDOWN.to_i].min
            end
          # Backoff memory outlives the gate so the retry after it escalates;
          # success clears both keys and resets the ladder.
          Discourse.redis.set(backoff, cooldown, ex: 1.day.to_i)
          Discourse.redis.set(gate, "c", ex: cooldown)

          # Hold the last known results through backoff so a slow site degrades
          # to staleness instead of going dark once the normal TTL lapses.
          Discourse.cache.write(key, cached, expires_in: DEGRADED_CACHE_TTL) if cached

          cached&.except(:duration_ms)
        end
      end

      def self.compute(target_type)
        result = nil
        ActiveRecord::Base.transaction(requires_new: true) do
          DB.exec(<<~SQL, timeout: STATEMENT_TIMEOUT_MS)
            SELECT set_config('statement_timeout', LEAST(NULLIF(setting::int, 0), :timeout)::text, true)
            FROM pg_settings
            WHERE name = 'statement_timeout'
          SQL

          result =
            if target_type
              TARGET_CLASSES.fetch(target_type).progress_details
            else
              { targets: TARGET_CLASSES.values.map(&:progress_summary) }
            end

          # Restore the local timeout even inside an outer transaction.
          raise ActiveRecord::Rollback
        end
        result
      end

      def self.cache_key(target_type)
        settings = [
          SiteSetting.content_localization_supported_locales,
          SiteSetting.ai_translation_backfill_start_date,
          SiteSetting.ai_translation_include_bot_content,
          SiteSetting.ai_translation_personal_messages,
          DiscourseAi::Translation.category_scope_cache_key,
        ]
        "discourse-ai:translation-progress:v3:#{target_type || "overview"}:#{Digest::SHA1.hexdigest(settings.join(":"))}"
      end

      def self.fresh?(cached)
        cached && Time.iso8601(cached[:cached_at]) >= STALE_AFTER.ago
      end

      def self.enqueue_refresh(key, target_type, cached = nil)
        ttl = guard_ttl(cached)
        return unless Discourse.redis.set("#{key}:enqueued", "1", nx: true, ex: ttl)

        begin
          Jobs.enqueue(:refresh_ai_translation_progress, target_type ? { target_type: } : {})
        rescue StandardError
          # Never leave the gate orphaned for a job that does not exist.
          Discourse.redis.del("#{key}:enqueued")
          raise
        end
      rescue StandardError => e
        Discourse.warn_exception(e, message: "Failed to enqueue AI translation progress refresh")
      end

      # Bounds in-flight duplicates and crashed-job windows; scales with observed
      # cost but never drops below the default. Timeout backoff is separate.
      def self.guard_ttl(cached)
        duration_ms = cached && cached[:duration_ms]
        return ENQUEUE_GUARD_TTL.to_i unless duration_ms.is_a?(Numeric)

        (duration_ms * GUARD_PACING_MULTIPLIER / 1_000.0).clamp(
          ENQUEUE_GUARD_TTL.to_i,
          MAX_ENQUEUE_GUARD_TTL.to_i,
        ).to_i
      end

      private_class_method :fetch_cached,
                           :compute,
                           :cache_key,
                           :fresh?,
                           :enqueue_refresh,
                           :guard_ttl
    end
  end
end
