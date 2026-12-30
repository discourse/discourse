# frozen_string_literal: true

module DiscourseAi
  module AiModeration
    class ReviewableSuggestionPolicy
      SAFE_NEGATIVE_ACTIONS = {
        "ReviewableQueuedPost" => %w[approve_post approve_post_closed],
        "ReviewableUser" => %w[user-approve_user],
        "ReviewablePost" => %w[post-approve post-approve_and_restore post-approve_and_unhide],
        "ReviewableLiveUser" => %w[live/session-disagree],
        "ReviewableFlaggedPost" => %w[post-disagree_and_restore post-disagree],
        "ReviewableFlaggedProfile" => %w[user_profile-dismiss_profile_flag],
        "ReviewableChatMessage" => %w[chat_message-disagree_and_restore chat_message-disagree],
        "ReviewableAiPost" => %w[post-disagree_and_restore post-disagree],
        "ReviewableAiChatMessage" => %w[chat_message-disagree_and_restore chat_message-disagree],
        "ReviewablePostVotingComment" => %w[
          post_voting_comment-disagree_and_restore
          post_voting_comment-disagree
        ],
      }.freeze

      SUPPORTED_TYPES = SAFE_NEGATIVE_ACTIONS.keys.freeze
      SCORE_REQUIRED_TYPES =
        (SUPPORTED_TYPES - %w[ReviewableQueuedPost ReviewableAiChatMessage ReviewableAiPost]).freeze

      ALLOWED_INTERVENTION_SERVER_ACTIONS = %w[
        reject_post
        reject_and_delete
        reject_and_keep_deleted
        reject_and_silence
        reject_and_suspend
        delete_user
        delete_user_block
        delete_and_block_user
        silence_user
        suspend_user
        agree_and_hide
        agree_and_keep_hidden
        agree_and_keep_deleted
        delete_and_agree
        delete_and_agree_replies
        agree_and_silence
        agree_and_suspend
        remove_profile_content
        agree_and_delete
      ].freeze

      NON_SPAM_INTERVENTIONS = %w[
        agree_and_edit
        agree_and_keep
        agree_and_keep_comment
        agree_and_keep_message
        agree_profile_flag
        revise_and_reject_post
      ].freeze

      QUEUED_SPAM_REASONS = %w[fast_typer email_spam].freeze

      attr_reader :action, :assessment, :suggestion_id, :ranked_action, :action_probabilities

      def initialize(item, guardian, actions: nil)
        @item = item
        @guardian = guardian
        suggestion = item.ai_reviewable_suggestion
        @assessment = suggestion&.assessment || { outcome: "waiting" }
        name = assessment[:action_name] || suggestion&.action_name
        return if !name || assessment[:outcome] == "waiting"

        available = (actions || item.actions_for(guardian).to_a).index_by(&:action_name)
        candidate = available[name]
        if !candidate || self.class.missing_message?(item)
          assessment.delete(:action_confidence)
          assessment.delete(:confidence) if suggestion.evaluation_mode == "action"
        elsif assessment[:action_name]
          @action = candidate
          @suggestion_id = suggestion.id
        elsif assessment[:detail] == "action_uncertain" && suggestion.action_probabilities.present?
          @ranked_action = candidate
          @action_probabilities = suggestion.action_probabilities.slice(*available.keys)
        end
      end

      def can_apply?(id, server_action, bulk:, lifts_silence:)
        @item.pending? && ReviewQueue.enabled_for_item?(@guardian, @item) && action &&
          suggestion_id == Integer(id, exception: false) && action.server_action == server_action &&
          !blocked_reason(bulk:) && lifts_silence? == lifts_silence
      end

      def unavailable?
        assessment[:action_name].present? && !action
      end

      def blocked_reason(bulk: true)
        return "unavailable" if unavailable?
        return unless action
        return "silenced" if affects_silence? && !lifts_silence?
        return unless bulk
        if @item.topic&.private_message? || @item.payload&.key?("transcript_topic_id") ||
             @item.target.try(:chat_channel)&.direct_message_channel?
          return "private"
        end
        if %w[approve_post_closed revise_and_reject_post].include?(action.server_action) ||
             action.client_action.present? || action.require_reject_reason.present? ||
             action.custom_modal.present? ||
             (action.dsa_classification_required && DsaStatementOfRecord.classification_enabled?)
          "needs_input"
        end
      end

      def bulk_blocked_reason(claimed_topics)
        reason = blocked_reason
        return reason if reason || !action
        return if SiteSetting.reviewable_claiming == "disabled" || @item.topic_id.blank?

        claim = claimed_topics[@item.topic_id]
        if claim
          "claimed_by_other" if claim.user_id != @guardian.user.id
        elsif SiteSetting.reviewable_claiming == "required"
          "must_claim"
        end
      end

      def affects_silence?
        return true if action.penalty_effect == :lifts_penalty
        %w[approve_post approve_post_closed].include?(action.server_action) &&
          @item.target_user&.silenced?
      end

      def lifts_silence?
        return false unless affects_silence?
        @item.author_penalties.any? do |penalty|
          penalty.kind == :silence && penalty.from_this_target && penalty.automatic
        end
      end

      def self.ready?(reviewable)
        !SCORE_REQUIRED_TYPES.include?(reviewable.type) ||
          reviewable.scores_for_decision.any?(&:pending?)
      end

      def self.evaluation_mode_for(reviewable, actions)
        return "manual" if actions.empty? || !SUPPORTED_TYPES.include?(reviewable.type)
        scores = reviewable.scores_for_decision.select(&:pending?)
        score_types = ReviewableScore.types
        types = scores.map(&:reviewable_score_type).uniq
        return "manual" if reviewable.potentially_illegal? || types.include?(score_types[:illegal])
        return "issue" if scores.empty?

        case reviewable.type
        when "ReviewableUser"
          return approval_reasons?(scores, %w[suspect_user]) ? "spam" : "manual"
        when "ReviewableQueuedPost"
          return "manual" if scores.any? { |score| score.reason == "email_auth_res_enqueue" }
          return "spam" if approval_reasons?(scores, QUEUED_SPAM_REASONS)
        end

        if scores.all? { |score| %w[watched_word auto_silence_regex].include?(score.reason) }
          return "watched_word"
        end

        type = score_types.key(types.first) if types.one?
        %i[spam inappropriate off_topic].include?(type) ? type.to_s : "issue"
      end

      def self.approval_reasons?(scores, reasons)
        needs_approval = ReviewableScore.types[:needs_approval]
        scores.all? do |score|
          score.reviewable_score_type == needs_approval && reasons.include?(score.reason)
        end
      end

      def self.intervention?(action)
        ALLOWED_INTERVENTION_SERVER_ACTIONS.include?(action.server_action)
      end

      def self.consistent_action_names(reviewable, actions, mode, negative:)
        return SAFE_NEGATIVE_ACTIONS.fetch(reviewable.type) & actions.keys if negative

        actions.filter_map do |name, action|
          if intervention?(action) ||
               (mode != "spam" && NON_SPAM_INTERVENTIONS.include?(action.server_action))
            name
          end
        end
      end

      def self.missing_target?(reviewable, post)
        return reviewable.payload&.dig("raw").blank? if reviewable.type == "ReviewableQueuedPost"
        return true if reviewable.type == "ReviewableFlaggedProfile" && reviewable.payload.blank?
        return post.nil? if reviewable.target_type == "Post"
        missing_message?(reviewable) || reviewable.target.blank?
      end

      def self.missing_message?(item)
        %w[ReviewableAiChatMessage ReviewableChatMessage].include?(item.type) &&
          item.payload.to_h.values_at("message", "message_cooked").none?(&:present?)
      end
    end
  end
end
