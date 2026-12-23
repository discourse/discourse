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
    UNAVAILABLE_KEY = "ai_reviewable_suggestions_rescanning_unavailable"
    UNAVAILABLE_DONE_KEY = "ai_reviewable_suggestions_rescanned_unavailable"
    RESCAN_TTL = 30.minutes.to_i
    BACKOFF_KEY = "ai_reviewable_suggestions_backoff"
    RETRY_DELAY = 10.minutes

    def self.scanning?
      Discourse.redis.exists?(ACTIVE_KEY)
    end

    def self.rescanning_unavailable?
      Discourse.redis.exists?(UNAVAILABLE_KEY)
    end

    def self.unavailable_progress
      total, done = Discourse.redis.mget(UNAVAILABLE_KEY, UNAVAILABLE_DONE_KEY)
      return unless total
      { total: total.to_i, done: [done.to_i, total.to_i].min }
    end

    def self.deferred_until
      Discourse
        .redis
        .zrangebyscore(BACKOFF_KEY, "(#{Time.now.to_i}", "+inf", with_scores: true)
        .to_h
        .transform_keys!(&:to_i)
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

    def self.request_scan!(rescan_by: nil, unavailable: false)
      return unless Jobs::SuggestReviewableAction.enabled?

      if rescan_by
        # Replacements have new IDs, even when the model remains uncertain.
        through = AiReviewableSuggestion.maximum(:id)
        if unavailable
          total =
            DiscourseAi::AiModeration::ReviewQueue.unavailable_summary(rescan_by.guardian)[
              :unavailable
            ]
          unless total && Discourse.redis.set(UNAVAILABLE_KEY, total, nx: true, ex: RESCAN_TTL)
            return
          end
          Discourse.redis.setex(UNAVAILABLE_DONE_KEY, RESCAN_TTL, 0)
        end
        Jobs.enqueue(self, rescan_by: rescan_by.id, unavailable:, through:)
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
      Discourse.redis.zremrangebyscore(BACKOFF_KEY, "-inf", Time.now.to_i)
      ids = pending_batch(args)
      if process_batch(ids, args) && ids.size == BATCH_SIZE
        options = args.slice(:rescan_by, :through, :unavailable)
        if args[:unavailable]
          Discourse.redis.expire(UNAVAILABLE_KEY, RESCAN_TTL)
          Discourse.redis.expire(UNAVAILABLE_DONE_KEY, RESCAN_TTL)
          options[:after] = ids.last.first
        end
        Jobs.enqueue_in(2.seconds, self.class, options)
        continuing = true
      end
    ensure
      Discourse.redis.del(ACTIVE_KEY) unless continuing || args[:rescan_by]
      if args[:unavailable] && !continuing
        Discourse.redis.del(UNAVAILABLE_KEY, UNAVAILABLE_DONE_KEY)
      end
    end

    private

    def process_batch(ids, args)
      suggest = Jobs::SuggestReviewableAction.new
      failures = 0
      ids.each do |id, suggestion_id|
        return false if !args[:rescan_by] && self.class.paused?
        begin
          options = { reviewable_id: id }
          options[:rescan_id] = suggestion_id if args[:rescan_by]
          options[:unavailable_for] = args[:rescan_by] if args[:unavailable]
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
        Discourse.redis.incr(UNAVAILABLE_DONE_KEY) if args[:unavailable]
      end
      true
    end

    def defer(id)
      Discourse.redis.zadd(BACKOFF_KEY, RETRY_DELAY.from_now.to_i, id.to_s)
      Discourse.redis.expire(BACKOFF_KEY, 15.minutes.to_i)
    end

    def pending_batch(args)
      deferred = self.class.deferred_until.keys
      if args[:rescan_by]
        admin = User.find_by(id: args[:rescan_by], admin: true)
        return [] unless admin && args[:through]
        queue = DiscourseAi::AiModeration::ReviewQueue
        items =
          Reviewable
            .list_for(admin, preload: false)
            .where.not(id: deferred)
            .where("ai_reviewable_suggestions.id <= ?", args[:through])
        if args[:unavailable]
          items = items.where("reviewables.id > ?", args[:after]) if args[:after]
          return(
            queue
              .unavailable_items(items, admin.guardian)
              .first(BATCH_SIZE)
              .map { |item| [item.id, item.ai_reviewable_suggestion.id] }
          )
        end
        scope = queue.filter(items, "uncertain")
      else
        scope =
          Reviewable
            .pending
            .where.not(id: deferred)
            .left_joins(:ai_reviewable_suggestion)
            .where(AiReviewableSuggestion::WAITING_SQL)
            .order(created_at: :desc, id: :desc)
      end
      scope.limit(BATCH_SIZE).pluck("reviewables.id", "ai_reviewable_suggestions.id")
    end
  end
end
