# frozen_string_literal: true

module DiscourseAi
  module Translation
    class Progress
      CACHE_VERSION = 3
      CACHE_TTL = 24.hours
      DETAIL_CACHE_VERSION = 3
      DETAIL_CACHE_TTL = 24.hours
      STALE_AFTER = 2.hours
      ENQUEUE_GUARD_TTL = 5.minutes
      VIEW_TTL = 24.hours
      INTEREST_TTL = 7.days
      SLOW_REFRESH_INTERVAL = 6.hours
      MUTEX_VALIDITY = 5.minutes
      STATEMENT_TIMEOUT_MS = 30_000
      TARGET_CLASSES = {
        "post" => PostCandidates,
        "topic" => TopicCandidates,
        "category" => CategoryCandidates,
        "tag" => TagCandidates,
      }.freeze
      TARGETS = TARGET_CLASSES.values.freeze

      def self.fetch
        note_viewed
        key = cache_key
        cached = Discourse.cache.read(key)
        if cached
          enqueue_refresh(key) if stale?(cached)
          return cached
        end

        enqueue_refresh(key)
        { status: "computing", cached_at: nil, targets: [] }
      end

      def self.fetch_detail(target_type)
        TARGET_CLASSES.fetch(target_type) { raise ArgumentError, target_type }
        note_viewed
        key = detail_cache_key(target_type)
        cached = Discourse.cache.read(key)
        if cached
          enqueue_refresh(key, target_type:) if stale?(cached)
          return cached
        end

        enqueue_refresh(key, target_type:)
        { status: "computing", cached_at: nil, target_type:, locales: [] }
      end

      def self.refresh_overview(force: false)
        key = cache_key

        DistributedMutex.synchronize(mutex_key(key), validity: MUTEX_VALIDITY) do
          if !force && (cached = Discourse.cache.read(key)) && !stale?(cached)
            clear_enqueue_guard(key)
            return cached
          end

          payload =
            with_statement_timeout do
              {
                status: "ready",
                cached_at: Time.now.utc.iso8601,
                targets: TARGETS.map(&:progress_summary),
              }
            end

          Discourse.cache.write(key, payload, expires_in: CACHE_TTL)
          clear_enqueue_guard(key)
          payload
        end
      rescue ActiveRecord::QueryCanceled, PG::QueryCanceled => e
        Discourse.warn_exception(e, message: "Timed out computing AI translation progress overview")
        Discourse.cache.read(key)
      end

      def self.refresh_detail(target_type, force: false)
        candidate_class = TARGET_CLASSES.fetch(target_type) { raise ArgumentError, target_type }
        key = detail_cache_key(target_type)

        DistributedMutex.synchronize(mutex_key(key), validity: MUTEX_VALIDITY) do
          if !force && (cached = Discourse.cache.read(key)) && !stale?(cached)
            clear_enqueue_guard(key)
            return cached
          end

          payload =
            with_statement_timeout do
              candidate_class.progress_details.merge(
                status: "ready",
                cached_at: Time.now.utc.iso8601,
              )
            end

          Discourse.cache.write(key, payload, expires_in: DETAIL_CACHE_TTL)
          clear_enqueue_guard(key)
          payload
        end
      rescue ActiveRecord::QueryCanceled, PG::QueryCanceled => e
        Discourse.warn_exception(
          e,
          message: "Timed out computing AI translation progress detail for #{target_type}",
        )
        Discourse.cache.read(key)
      end

      def self.refresh_all
        begin
          refresh_overview(force: true)
        rescue StandardError => e
          Discourse.warn_exception(e, message: "Failed to refresh AI translation progress overview")
        end

        TARGET_CLASSES.each_key do |target_type|
          refresh_detail(target_type, force: true)
        rescue StandardError => e
          Discourse.warn_exception(
            e,
            message: "Failed to refresh AI translation progress detail for #{target_type}",
          )
        end

        mark_refreshed
      end

      def self.supported_target?(target_type)
        TARGET_CLASSES.key?(target_type)
      end

      # Scheduled refreshes decay with admin interest: fast for 24h after a
      # view, a slow trickle for a week, then nothing until someone looks.
      def self.note_viewed
        Discourse.redis.set(view_key, "1", ex: VIEW_TTL.to_i)
        Discourse.redis.set(interest_key, "1", ex: INTEREST_TTL.to_i)
      rescue Redis::BaseError
        nil
      end

      def self.viewed_recently?
        Discourse.redis.exists?(view_key)
      end

      def self.interest_recent?
        Discourse.redis.exists?(interest_key)
      end

      def self.slow_refresh_due?
        last = Discourse.redis.get(slow_refresh_key)
        last.blank? || last.to_i <= SLOW_REFRESH_INTERVAL.ago.to_i
      end

      def self.mark_refreshed
        Discourse.redis.set(slow_refresh_key, Time.now.to_i, ex: INTEREST_TTL.to_i)
      rescue Redis::BaseError
        nil
      end

      def self.cache_key
        [
          "discourse-ai",
          "translation-progress-overview",
          "v#{CACHE_VERSION}",
          *settings_cache_key_parts,
        ].join(":")
      end

      def self.detail_cache_key(target_type)
        [
          "discourse-ai",
          "translation-progress-detail",
          "v#{DETAIL_CACHE_VERSION}",
          target_type,
          *settings_cache_key_parts,
        ].join(":")
      end

      def self.settings_cache_key_parts
        [
          SiteSetting.content_localization_supported_locales,
          SiteSetting.ai_translation_backfill_start_date,
          SiteSetting.ai_translation_include_bot_content,
          SiteSetting.ai_translation_personal_messages,
          DiscourseAi::Translation.category_scope_cache_key,
        ]
      end

      def self.view_key
        "discourse-ai:translation-progress:viewed"
      end

      def self.interest_key
        "discourse-ai:translation-progress:interest"
      end

      def self.slow_refresh_key
        "discourse-ai:translation-progress:slow-refreshed-at"
      end

      def self.mutex_key(key)
        "discourse_ai_translation_progress_#{Digest::SHA1.hexdigest(key)}"
      end

      def self.enqueue_guard_key(key)
        "discourse_ai_translation_progress_enqueued_#{Digest::SHA1.hexdigest(key)}"
      end

      def self.stale?(cached)
        cached_at = cached[:cached_at]
        return true if cached_at.blank?

        Time.iso8601(cached_at) < STALE_AFTER.ago
      rescue ArgumentError
        true
      end

      def self.enqueue_refresh(key, target_type: nil)
        unless Discourse.redis.set(
                 enqueue_guard_key(key),
                 "1",
                 nx: true,
                 ex: ENQUEUE_GUARD_TTL.to_i,
               )
          return
        end

        args = target_type ? { target_type: } : {}
        Jobs.enqueue(:refresh_ai_translation_progress, args)
      rescue Redis::BaseError => e
        Discourse.warn_exception(e, message: "Failed to enqueue AI translation progress refresh")
      end

      def self.clear_enqueue_guard(key)
        Discourse.redis.del(enqueue_guard_key(key))
      rescue Redis::BaseError
        nil
      end

      def self.with_statement_timeout(timeout_ms = STATEMENT_TIMEOUT_MS)
        connection = ActiveRecord::Base.connection
        previous_timeout =
          connection.select_value("SHOW statement_timeout") if connection.transaction_open?

        connection.transaction(requires_new: true) do
          connection.execute("SET LOCAL statement_timeout = '#{timeout_ms.to_i}ms'")

          result = yield

          if previous_timeout
            connection.execute(
              "SET LOCAL statement_timeout = #{connection.quote(previous_timeout)}",
            )
          end

          result
        end
      end

      private_class_method :cache_key,
                           :detail_cache_key,
                           :settings_cache_key_parts,
                           :mutex_key,
                           :enqueue_guard_key,
                           :stale?,
                           :enqueue_refresh,
                           :clear_enqueue_guard,
                           :with_statement_timeout,
                           :view_key,
                           :interest_key,
                           :slow_refresh_key
    end
  end
end
