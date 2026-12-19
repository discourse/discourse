# frozen_string_literal: true

class AiReviewableSuggestion < ActiveRecord::Base
  belongs_to :reviewable, inverse_of: :ai_reviewable_suggestion
  belongs_to :decision_model

  VERDICTS = {
    "spam" => %w[spam not_spam],
    "inappropriate" => %w[inappropriate appropriate],
    "off_topic" => %w[off_topic on_topic],
    "watched_word" => %w[issue no_issue],
    "issue" => %w[issue no_issue],
  }.freeze

  WAITING_SQL = <<~SQL.squish
    ai_reviewable_suggestions.id IS NULL OR
    ai_reviewable_suggestions.reviewable_version <> reviewables.version
  SQL

  def self.outcome_sql
    no_other_concern =
      "other_concern_probability < 0.5 AND 1.0 - other_concern_probability >= :detection"
    sql = <<~SQL.squish
      CASE
        WHEN #{WAITING_SQL} THEN 'waiting'
        WHEN outcome_detail IS NOT NULL THEN 'uncertain'
        WHEN evaluation_mode = 'spam' AND spam_probability < 0.5 AND 1.0 - spam_probability >= :detection
          AND #{no_other_concern} AND negative_action_name IS NOT NULL THEN 'not_spam'
        WHEN action_name IS NULL OR confidence IS NULL OR confidence < :action THEN 'uncertain'
        WHEN evaluation_mode = 'spam' AND spam_probability > 0.5 AND spam_probability >= :detection THEN 'spam'
        WHEN evaluation_mode = 'action' AND confidence >= :detection THEN 'other'
        WHEN evaluation_mode IN (:issue_modes) AND (
          (issue_probability > 0.5 AND issue_probability >= :detection) OR
          (issue_probability < 0.5 AND 1.0 - issue_probability >= :detection AND #{no_other_concern})
        ) THEN 'other'
        ELSE 'uncertain'
      END
    SQL
    params = {
      issue_modes: VERDICTS.keys - ["spam"],
      detection: SiteSetting.ai_reviewable_detection_min_confidence,
      action: SiteSetting.ai_reviewable_action_min_confidence,
    }
    Arel.sql(sanitize_sql_array([sql, params]))
  end

  def stale_for?(record = reviewable)
    reviewable_version && reviewable_version != record.version
  end

  def assessment
    return { outcome: "waiting" } if stale_for?

    result = { custom_instructions_used:, outcome: "uncertain", detail: outcome_detail }
    if (verdicts = VERDICTS[evaluation_mode])
      probability = evaluation_mode == "spam" ? spam_probability : issue_probability
      detection_assessment(result, probability, *verdicts)
    elsif evaluation_mode == "action"
      # Older decisions have a single score, so don't let the lower action cutoff alone qualify them.
      result[:confidence] = confidence if action_name.present?
      result[:detail] ||= if action_name.blank? || confidence.nil?
        "refused"
      elsif confidence < SiteSetting.ai_reviewable_action_min_confidence ||
            confidence < SiteSetting.ai_reviewable_detection_min_confidence
        "weak_action"
      end
      result.merge!(outcome: "other", action_name:) unless result[:detail]
    end
    result
  end

  private

  def detection_assessment(result, probability, positive_verdict, negative_verdict)
    return result.merge!(detail: outcome_detail || "refused") if probability.nil?

    detection_threshold = SiteSetting.ai_reviewable_detection_min_confidence
    negative = probability < 0.5
    verdict = negative ? negative_verdict : positive_verdict
    result[:verdict] = verdict unless probability == 0.5
    result[:confidence] = negative ? 1 - probability : probability
    result[:action_confidence] = confidence unless verdict == "not_spam"
    result[:detail] ||= if probability == 0.5 || result[:confidence] < detection_threshold
      "weak_verdict"
    elsif negative && !other_concerns_cleared?(detection_threshold)
      "manual"
    elsif verdict == "not_spam"
      "no_safe_action" unless negative_action_name
    elsif !action_name || !confidence ||
          confidence < SiteSetting.ai_reviewable_action_min_confidence
      "action_uncertain"
    end
    return if result[:detail]

    result.merge!(
      outcome: evaluation_mode == "spam" ? verdict : "other",
      action_name: verdict == "not_spam" ? negative_action_name : action_name,
    )
  end

  def other_concerns_cleared?(threshold)
    other_concern_probability && other_concern_probability < 0.5 &&
      1 - other_concern_probability >= threshold
  end
end

# == Schema Information
#
# Table name: ai_reviewable_suggestions
#
#  id                        :bigint           not null, primary key
#  action_name               :string
#  action_probabilities      :jsonb
#  confidence                :float
#  custom_instructions_used  :boolean          default(FALSE), not null
#  evaluation_mode           :string           default("action"), not null
#  issue_probability         :float
#  negative_action_name      :string
#  other_concern_probability :float
#  outcome_detail            :string
#  reviewable_version        :integer
#  spam_probability          :float
#  created_at                :datetime         not null
#  updated_at                :datetime         not null
#  decision_model_id         :bigint           not null
#  reviewable_id             :bigint           not null
#
# Indexes
#
#  index_ai_reviewable_suggestions_on_reviewable_id  (reviewable_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (reviewable_id => reviewables.id) ON DELETE => cascade
#
