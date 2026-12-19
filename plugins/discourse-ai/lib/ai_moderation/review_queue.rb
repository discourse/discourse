# frozen_string_literal: true

module DiscourseAi
  module AiModeration
    module ReviewQueue
      ACTION_BATCH_SIZE = 250
      # bounds the per-request availability checks on large queues
      CHECK_LIMIT = 500
      OUTCOMES = %w[not_spam spam other uncertain waiting].freeze
      REASONS = %w[
        fast_typer
        suspect_user
        auto_silence_regex
        watched_word
        email_spam
        email_auth_res_enqueue
        post_count
        group
        new_topics_unless_allowed_groups
        category
        staged
        must_approve_users
        invite_only
        contains_media
        queued_by_staff
      ].freeze

      def self.invalidate(item)
        return unless item.pending?

        # An edit may be part of a pending moderator action. Its review version belongs to core.
        AiReviewableSuggestion.where(reviewable_id: item.id).delete_all
        item.reset_ai_reviewable_suggestion
        Jobs::SuggestReviewableAction.enqueue_for(item)
      end

      def self.enabled?
        SiteSetting.discourse_ai_enabled && SiteSetting.ai_reviewable_action_suggestions_enabled
      end

      def self.enabled_for_item?(guardian, item)
        enabled? &&
          (guardian.is_staff? || guardian.moderated_category_ids.include?(item.category_id))
      end

      def self.reason_options
        return [] unless enabled?

        REASONS.map do |reason|
          {
            id: "reason:#{reason}",
            name: I18n.t("discourse_ai.review_queue.reasons.#{reason}"),
            value: reason,
          }
        end
      end

      def self.filter(items, outcome, status: :pending)
        return items unless status == :pending && enabled? && OUTCOMES.include?(outcome)

        items.left_joins(:ai_reviewable_suggestion).where(
          "(#{AiReviewableSuggestion.outcome_sql}) = ?",
          outcome,
        )
      end

      def self.with_suggested_action(items)
        items
          .reorder(nil)
          .left_joins(:ai_reviewable_suggestion)
          .where("(#{AiReviewableSuggestion.outcome_sql}) NOT IN ('uncertain', 'waiting')")
          .preload(
            :ai_reviewable_suggestion,
            :reviewable_scores,
            :topic,
            target_created_by: :user_stat,
            target: [:user_stat, { topic: :category }],
          )
      end

      def self.preload_action_topics(items)
        # Checking whether a first post can be deleted checks its topic's category status.
        topics =
          items.filter_map do |item|
            next unless item.target_type == "Post"
            post = item.target
            post.topic if post&.is_first_post?
          end
        Topic.preload_category_topic_status(topics)
      end

      # Returns true when candidates beyond `check_limit` were left unchecked.
      def self.each_action_batch(items, check_limit: nil, **batch_options)
        relation = with_suggested_action(items)
        relation = relation.limit(check_limit + 1) if check_limit
        checked = 0
        more = false
        relation.find_in_batches(batch_size: ACTION_BATCH_SIZE, **batch_options) do |batch|
          if check_limit && checked + batch.size > check_limit
            more = true
            batch = batch.first(check_limit - checked)
          end
          checked += batch.size
          next if batch.empty?

          preload_action_topics(batch)
          yield batch
        end
        more
      end

      def self.unavailable_items(items, guardian, check_limit: nil)
        return enum_for(__method__, items, guardian, check_limit:) unless block_given?

        each_action_batch(items, check_limit:) do |batch|
          batch.each do |item|
            yield item if ReviewableSuggestionPolicy.new(item, guardian).unavailable?
          end
        end
      end

      def self.unavailable_summary(guardian)
        backfill = Jobs::ReviewableSuggestionsBackfill
        return { rescanning_unavailable: true } if backfill.rescanning_unavailable?

        deferred = backfill.deferred_until
        items = Reviewable.list_for(guardian.user, preload: false)
        ready = 0
        delayed = 0
        retry_at = nil
        capped =
          unavailable_items(items, guardian, check_limit: CHECK_LIMIT) do |item|
            if (expires_at = deferred[item.id])
              delayed += 1
              retry_at = expires_at if !retry_at || expires_at < retry_at
            else
              ready += 1
            end
          end
        {
          rescanning_unavailable: false,
          unavailable: ready,
          unavailable_capped: capped,
          unavailable_deferred: delayed,
          unavailable_retry_after: retry_at && [retry_at.to_i - Time.now.to_i, 1].max,
        }
      end

      def self.eligible_page(items, guardian, offset:, limit:, modal_actions:)
        # Availability depends on the viewer and current topic claims. Keep only the requested
        # page while counting eligible suggestions in the same order as Reviewable.list_for.
        rows = []
        total = 0
        capped =
          each_action_batch(
            items,
            check_limit: CHECK_LIMIT,
            cursor: %i[score created_at id],
            order: %i[desc desc asc],
          ) do |batch|
            claims = ReviewableClaimedTopic.claimed_hash(batch.filter_map(&:topic_id))
            batch.each do |item|
              policy = ReviewableSuggestionPolicy.new(item, guardian)
              next if !policy.action || modal_actions.include?(policy.action.server_action)
              next if policy.bulk_blocked_reason(claims)

              rows << item if total >= offset && rows.size < limit
              total += 1
            end
          end
        [rows, total, capped]
      end

      def self.counts(user, score_type = nil)
        Reviewable
          .list_for(user, score_type:, preload: false)
          .reorder(nil)
          .left_joins(:ai_reviewable_suggestion)
          .group(AiReviewableSuggestion.outcome_sql)
          .count
      end

      def self.summary(user, score_type)
        overall = counts(user)
        filtered = score_type ? counts(user, score_type) : overall
        total = overall.values.sum
        waiting = overall.fetch("waiting", 0)
        summary = {
          total:,
          scanned: total - waiting,
          counts: OUTCOMES.index_with { |outcome| filtered.fetch(outcome, 0) },
          score_types: Reviewable.reason_filter_options(user),
          scanning:
            (user.staff? || waiting.positive?) && Jobs::ReviewableSuggestionsBackfill.scanning?,
        }
        return summary unless user.staff?

        summary.merge(paused: Jobs::ReviewableSuggestionsBackfill.paused?, blocker: scan_blocker)
      end

      def self.scan_blocker
        model = DiscourseAi::Configuration::Feature.review_queue_model
        return "no_model" unless model
        unless DecisionModelCreditAllocation.credits_available?(
                 model,
                 Jobs::SuggestReviewableAction::FEATURE_NAME,
               )
          "no_credits"
        end
      end
    end
  end
end
