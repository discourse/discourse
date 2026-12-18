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

        items =
          Reviewable
            .list_for(
              current_user,
              score_type:,
              additional_filters: {
                ai_outcome: outcome,
              },
              limit: PER_PAGE,
              offset: (page - 1) * PER_PAGE,
            )
            .order(:id)
            .to_a
        Reviewable.preload_author_penalties(items)
        claims = ReviewableClaimedTopic.claimed_hash(items.filter_map(&:topic_id))
        suggestions =
          serialize_data(items, AiReviewableSuggestionSerializer, claimed_topics: claims)
        total = outcome ? counts[outcome] : counts.values.sum
        render json: {
                 suggestions:,
                 total:,
                 summary:,
                 page:,
                 pages: [1, total.fdiv(PER_PAGE).ceil].max,
               }
      end

      def summary
        render json: ReviewQueue.summary(current_user, score_type)
      end

      def scan
        backfill = Jobs::ReviewableSuggestionsBackfill
        case params[:operation]
        when "pause"
          backfill.paused = true
        when "start", "rescan"
          raise Discourse::InvalidAccess if ReviewQueue.scan_blocker
          backfill.request_scan!(rescan_by: (current_user if params[:operation] == "rescan"))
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
