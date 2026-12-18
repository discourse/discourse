# frozen_string_literal: true

module DiscourseAi
  module AiModeration
    module ReviewQueue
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
