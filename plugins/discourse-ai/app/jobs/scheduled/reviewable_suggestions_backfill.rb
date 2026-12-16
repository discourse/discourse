# frozen_string_literal: true

module Jobs
  class ReviewableSuggestionsBackfill < ::Jobs::Scheduled
    every 5.minutes
    sidekiq_options queue: "low", retry: false
    cluster_concurrency 1

    BATCH_SIZE = 25
    MAX_CONSECUTIVE_FAILURES = 3
    PAUSED_KEY = "ai_reviewable_suggestions_backfill_paused"
    ACTIVE_KEY = "ai_reviewable_suggestions_scanning"
    BACKOFF_KEY = "ai_reviewable_suggestions_backoff"

    def self.scanning?
      Discourse.redis.exists?(ACTIVE_KEY)
    end

    def self.paused?
      Discourse.redis.get(PAUSED_KEY) == "1"
    end

    def self.paused=(value)
      if value
        Discourse.redis.set(PAUSED_KEY, "1")
        Discourse.redis.del(ACTIVE_KEY)
      else
        Discourse.redis.del(PAUSED_KEY)
      end
    end

    def self.request_scan!(rescan_by: nil)
      return unless Jobs::SuggestReviewableAction.enabled?

      if rescan_by
        # Replacements have new IDs, even when the model remains uncertain.
        Jobs.enqueue(self, rescan_by: rescan_by.id, through: AiReviewableSuggestion.maximum(:id))
      else
        self.paused = false
        Discourse.redis.setex(ACTIVE_KEY, 300, "1")
        Jobs.enqueue(self)
      end
    end

    def execute(args)
      return unless Jobs::SuggestReviewableAction.enabled?
      return if !args[:rescan_by] && self.class.paused?

      return if DiscourseAi::AiModeration::ReviewQueue.scan_blocker

      Discourse.redis.setex(ACTIVE_KEY, 300, "1") unless args[:rescan_by]
      scope = pending_scope(args)
      Discourse.redis.zremrangebyscore(BACKOFF_KEY, "-inf", Time.now.to_i)
      ids =
        scope
          .where.not(id: Discourse.redis.zrange(BACKOFF_KEY, 0, -1))
          .limit(BATCH_SIZE)
          .pluck("reviewables.id", "ai_reviewable_suggestions.id")
      if process_batch(ids, rescan: args[:rescan_by]) && ids.size == BATCH_SIZE
        Jobs.enqueue_in(2.seconds, self.class, args.slice(:rescan_by, :through))
        continuing = true
      end
    ensure
      Discourse.redis.del(ACTIVE_KEY) unless continuing || args[:rescan_by]
    end

    private

    def process_batch(ids, rescan:)
      suggest = Jobs::SuggestReviewableAction.new
      failures = 0
      ids.each do |id, suggestion_id|
        return false if !rescan && self.class.paused?
        begin
          options = { reviewable_id: id }
          options[:rescan_id] = suggestion_id if rescan
          unless suggest.execute(**options)
            return false if DiscourseAi::AiModeration::ReviewQueue.scan_blocker
            defer(id)
          end
          failures = 0
        rescue DiscourseAi::Decisions::CreditLimitExceeded
          return false
        rescue StandardError => e
          defer(id)
          Discourse.warn_exception(
            e,
            message: "Failed to backfill reviewable suggestion for reviewable #{id}",
          )
          failures += 1
          return false if failures >= MAX_CONSECUTIVE_FAILURES
        end
      end
      true
    end

    def defer(id)
      Discourse.redis.zadd(BACKOFF_KEY, 10.minutes.from_now.to_i, id.to_s)
      Discourse.redis.expire(BACKOFF_KEY, 15.minutes.to_i)
    end

    def pending_scope(args)
      if args[:rescan_by]
        admin = User.find_by(id: args[:rescan_by], admin: true)
        return Reviewable.none unless admin && args[:through]
        DiscourseAi::AiModeration::ReviewQueue.filter(
          Reviewable.list_for(admin, preload: false),
          "uncertain",
          user: admin,
        ).where("ai_reviewable_suggestions.id <= ?", args[:through])
      else
        Reviewable
          .pending
          .left_joins(:ai_reviewable_suggestion)
          .where(AiReviewableSuggestion::WAITING_SQL)
          .order(created_at: :desc, id: :desc)
      end
    end
  end
end
