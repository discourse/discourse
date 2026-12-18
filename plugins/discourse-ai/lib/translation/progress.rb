# frozen_string_literal: true

module DiscourseAi
  module Translation
    class Progress
      CACHE_TTL = 24.hours
      STALE_AFTER = 2.hours
      ENQUEUE_GUARD_TTL = 5.minutes
      TIMEOUT_COOLDOWN = 2.minutes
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
        enqueue_refresh(key, target_type) unless fresh?(cached)
        return cached if cached

        empty.merge(status: "computing", cached_at: nil)
      end

      def self.refresh(target_type = nil)
        key = cache_key(target_type)

        DistributedMutex.synchronize("#{key}:lock", validity: 5.minutes) do
          cached = Discourse.cache.read(key)
          unless fresh?(cached)
            cached = compute(target_type).merge(status: "ready", cached_at: Time.now.utc.iso8601)
            Discourse.cache.write(key, cached, expires_in: CACHE_TTL)
          end

          Discourse.redis.del("#{key}:enqueued")
          cached
        rescue ActiveRecord::QueryCanceled, PG::QueryCanceled => e
          Discourse.redis.set("#{key}:enqueued", "1", ex: TIMEOUT_COOLDOWN.to_i)
          Discourse.warn_exception(
            e,
            message: "Timed out computing AI translation progress for #{target_type || "overview"}",
          )
          cached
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

      def self.enqueue_refresh(key, target_type)
        unless Discourse.redis.set("#{key}:enqueued", "1", nx: true, ex: ENQUEUE_GUARD_TTL.to_i)
          return
        end

        Jobs.enqueue(:refresh_ai_translation_progress, target_type ? { target_type: } : {})
      rescue Redis::BaseError => e
        Discourse.warn_exception(e, message: "Failed to enqueue AI translation progress refresh")
      end

      private_class_method :fetch_cached, :compute, :cache_key, :fresh?, :enqueue_refresh
    end
  end
end
