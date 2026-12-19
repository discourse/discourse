# frozen_string_literal: true

module DiscourseAi
  module AiModeration
    class ReviewableSuggestionsController < ::ApplicationController
      PER_PAGE = 50

      requires_plugin PLUGIN_NAME
      requires_login

      before_action :check_xhr
      before_action :ensure_can_see_suggestions
      before_action :ensure_admin, only: :scan

      def index
        page = fetch_int_from_params(:page, default: 1, min: 1)
        outcome = params[:outcome].presence
        summary = ReviewQueue.summary(current_user, score_type)
        counts = summary[:counts]
        raise Discourse::InvalidParameters.new(:outcome) if outcome && !counts.key?(outcome)

        eligible_only = params[:eligible_only] == "true"
        items =
          Reviewable.list_for(
            current_user,
            preload: !eligible_only,
            score_type:,
            additional_filters: {
              ai_outcome: outcome,
            },
          ).order(:id)
        offset = (page - 1) * PER_PAGE
        if eligible_only
          items, total, total_capped =
            ReviewQueue.eligible_page(
              items,
              guardian,
              offset:,
              limit: PER_PAGE,
              modal_actions:
                params.slice(:modal_actions).permit(modal_actions: []).fetch(:modal_actions, []),
            )
        else
          items = items.limit(PER_PAGE).offset(offset).to_a
          ReviewQueue.preload_action_topics(items)
          total = outcome ? counts[outcome] : counts.values.sum
        end
        Reviewable.preload_author_penalties(items)
        claims = ReviewableClaimedTopic.claimed_hash(items.filter_map(&:topic_id))
        suggestions =
          serialize_data(items, AiReviewableSuggestionSerializer, claimed_topics: claims)
        render json: {
                 suggestions:,
                 total:,
                 total_capped: !!total_capped,
                 check_limit: ReviewQueue::CHECK_LIMIT,
                 summary:,
                 page:,
                 pages: [1, total.fdiv(PER_PAGE).ceil].max,
               }
      end

      def summary
        summary = ReviewQueue.summary(current_user, score_type)
        if current_user.admin? && params[:include_unavailable] == "true" && !summary[:blocker]
          summary.merge!(ReviewQueue.unavailable_summary(guardian))
        end
        render json: summary
      end

      def scan
        backfill = Jobs::ReviewableSuggestionsBackfill
        case params[:operation]
        when "pause"
          backfill.paused = true
        when "start", "rescan", "rescan_unavailable"
          raise Discourse::InvalidAccess if ReviewQueue.scan_blocker
          backfill.request_scan!(
            rescan_by: (current_user unless params[:operation] == "start"),
            unavailable: params[:operation] == "rescan_unavailable",
          )
        else
          raise Discourse::InvalidParameters.new(:operation)
        end
        head :no_content
      end

      private

      def score_type
        params[:score_type].presence&.to_s
      end

      def ensure_can_see_suggestions
        raise Discourse::InvalidAccess unless ReviewQueue.enabled? && guardian.can_see_review_queue?
      end
    end
  end
end
