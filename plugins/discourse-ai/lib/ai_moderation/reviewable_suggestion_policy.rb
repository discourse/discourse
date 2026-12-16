# frozen_string_literal: true

module DiscourseAi
  module AiModeration
    class ReviewableSuggestionPolicy
      SAFE_NEGATIVE_ACTIONS = {
        "ReviewableQueuedPost" => %w[approve_post approve_post_closed],
        "ReviewableUser" => %w[user-approve_user],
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

      SUPPORTED_TYPES = (SAFE_NEGATIVE_ACTIONS.keys + %w[ReviewablePost ReviewableLiveUser]).freeze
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

      QUEUED_SPAM_REASONS = %w[fast_typer email_spam].freeze

      attr_reader :action, :assessment, :suggestion_id

      def initialize(item, guardian, actions: nil)
        @item = item
        @guardian = guardian
        suggestion = item.ai_reviewable_suggestion
        @assessment = suggestion&.assessment || { outcome: "waiting" }
        name = assessment[:action_name]
        return if !name || self.class.missing_message?(item)

        actions ||= item.actions_for(guardian).to_a
        @action = actions.find { |candidate| candidate.action_name == name }
        @suggestion_id = suggestion.id if action
      end

      def can_apply?(id, server_action, bulk:, lifts_silence:)
        @item.pending? && ReviewQueue.enabled_for?(@guardian.user) && action &&
          suggestion_id == Integer(id, exception: false) && action.server_action == server_action &&
          !blocked_reason(bulk:) && lifts_silence? == lifts_silence
      end

      def blocked_reason(bulk: true)
        return "unavailable" if assessment[:action_name] && !action
        return unless action
        return "silenced" if affects_silence? && !lifts_silence?
        return unless bulk
        if @item.topic&.private_message? || @item.payload&.key?("transcript_topic_id") ||
             @item.target.try(:chat_channel)&.direct_message_channel?
          return "private"
        end
        if action.server_action == "approve_post_closed" || action.client_action.present? ||
             action.require_reject_reason.present? || action.custom_modal.present? ||
             (action.dsa_classification_required && DsaStatementOfRecord.classification_enabled?)
          "needs_input"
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
        illegal = ReviewableScore.types[:illegal]
        if reviewable.potentially_illegal? || scores.any? { |s| s.reviewable_score_type == illegal }
          return "manual"
        end
        return "action" if scores.empty?

        case reviewable.type
        when "ReviewableUser"
          return approval_reasons?(scores, %w[suspect_user]) ? "spam" : "manual"
        when "ReviewableQueuedPost"
          return "manual" if scores.any? { |score| score.reason == "email_auth_res_enqueue" }
          return "spam" if approval_reasons?(scores, QUEUED_SPAM_REASONS)
        else
          if SAFE_NEGATIVE_ACTIONS.key?(reviewable.type) &&
               scores.all? { |s| s.reviewable_score_type == ReviewableScore.types[:spam] }
            return "spam"
          end
        end
        "action"
      end

      def self.approval_reasons?(scores, reasons)
        needs_approval = ReviewableScore.types[:needs_approval]
        scores.all? do |score|
          score.reviewable_score_type == needs_approval && reasons.include?(score.reason)
        end
      end

      def self.safe_negative_action(reviewable, actions)
        SAFE_NEGATIVE_ACTIONS.fetch(reviewable.type, []).find { |name| actions.key?(name) }
      end

      def self.intervention?(action)
        ALLOWED_INTERVENTION_SERVER_ACTIONS.include?(action.server_action)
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
