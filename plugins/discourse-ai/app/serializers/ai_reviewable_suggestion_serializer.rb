# frozen_string_literal: true

class AiReviewableSuggestionSerializer < ApplicationSerializer
  EXCERPT_LENGTH = 240
  Policy = DiscourseAi::AiModeration::ReviewableSuggestionPolicy

  attributes :id,
             :type,
             :version,
             :suggestion_id,
             :created_at,
             :title,
             :excerpt,
             :username,
             :reasons,
             :assessment,
             :action,
             :blocked_reason

  delegate :suggestion_id, to: :policy

  def assessment
    result = policy.assessment
    return result unless result[:action_name]
    if policy.blocked_reason(bulk: false)
      return result.except(:action_name).merge(detail: "unavailable")
    end
    result.merge(lifts_silence: policy.lifts_silence?)
  end

  def inline_assessment
    result = assessment.merge(version: object.version)
    return result.merge(action.except(:server_action), suggestion_id:) if result[:action_name]
    return result unless policy.ranked_action

    result.merge(
      action_probabilities: policy.action_probabilities,
      ranked_action_label: action_label(policy.ranked_action),
    )
  end

  def title
    object.topic&.title.presence || object.payload&.dig("title").presence
  end

  def excerpt
    target = object.target
    text =
      target.try(:raw).presence || target.try(:message).presence ||
        object.payload&.values_at("raw", "message", "bio")&.find(&:present?)
    text.to_s.squish.truncate(EXCERPT_LENGTH).presence
  end

  def username
    object.target_user&.username || object.payload&.dig("username")
  end

  def reasons
    object
      .scores_for_decision
      .select(&:pending?)
      .filter_map do |score|
        if score.reason == "fast_typer" && (time = object.payload&.dig("typing_duration_msecs"))
          I18n.t(
            "discourse_ai.review_queue.fast_typing_time",
            seconds: time.to_i.fdiv(1000).round(1),
          )
        elsif DiscourseAi::AiModeration::ReviewQueue::REASONS.include?(score.reason)
          I18n.t("discourse_ai.review_queue.reasons.#{score.reason}")
        else
          ReviewableScore.type_title(ReviewableScore.types.key(score.reviewable_score_type))
        end
      end
      .uniq
  end

  def action
    candidate = policy.action
    return unless candidate
    destructive =
      Policy.intervention?(candidate) || candidate.confirm_destructive.present? ||
        candidate.button_class.to_s.include?("danger")
    { server_action: candidate.server_action, label: action_label(candidate), destructive: }
  end

  def blocked_reason
    reason = policy.blocked_reason
    return reason if reason
    return unless policy.action
    return if SiteSetting.reviewable_claiming == "disabled" || object.topic_id.blank?

    claim = @options[:claimed_topics][object.topic_id]
    if claim
      "claimed_by_other" if claim.user_id != scope.user.id
    elsif SiteSetting.reviewable_claiming == "required"
      "must_claim"
    end
  end

  def include_blocked_reason?
    blocked_reason.present?
  end

  private

  def policy
    @policy ||= Policy.new(object, scope, actions: @options[:actions])
  end

  def action_label(candidate)
    case candidate.server_action
    when "approve_user"
      I18n.t("discourse_ai.review_queue.approve_user")
    when "approve_post"
      return I18n.t("reviewables.actions.approve_topic.title") unless object.topic_id
      I18n.t("reviewables.actions.approve_post.action_title")
    else
      I18n.t(candidate.label)
    end
  end
end
