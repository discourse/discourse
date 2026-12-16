# frozen_string_literal: true

class AiReviewableSuggestion < ActiveRecord::Base
  belongs_to :reviewable, inverse_of: :ai_reviewable_suggestion
  belongs_to :decision_model

  WAITING_SQL = <<~SQL.squish
    ai_reviewable_suggestions.id IS NULL OR
    ai_reviewable_suggestions.reviewable_version <> reviewables.version
  SQL

  def self.outcome_sql(min_confidence: SiteSetting.ai_reviewable_action_min_confidence)
    sql = <<~SQL.squish
      CASE
        WHEN #{WAITING_SQL} THEN 'waiting'
        WHEN outcome_detail IS NOT NULL THEN 'uncertain'
        WHEN evaluation_mode = 'spam' AND spam_probability < 0.5 AND 1.0 - spam_probability >= :t
          AND other_concern_probability < 0.5 AND 1.0 - other_concern_probability >= :t
          AND negative_action_name IS NOT NULL THEN 'not_spam'
        WHEN evaluation_mode = 'spam' AND spam_probability > 0.5 AND spam_probability >= :t
          AND action_name IS NOT NULL AND confidence >= :t THEN 'spam'
        WHEN evaluation_mode = 'action' AND action_name IS NOT NULL AND confidence >= :t THEN 'other'
        ELSE 'uncertain'
      END
    SQL
    Arel.sql(sanitize_sql_array([sql, { t: min_confidence.to_f }]))
  end

  def stale_for?(record = reviewable)
    reviewable_version && reviewable_version != record.version
  end

  def assessment(min_confidence: SiteSetting.ai_reviewable_action_min_confidence)
    return { outcome: "waiting" } if stale_for?

    result = { custom_instructions_used:, outcome: "uncertain", detail: outcome_detail }
    if evaluation_mode == "spam"
      spam_assessment(result, min_confidence.to_f)
    elsif evaluation_mode == "action"
      result[:confidence] = confidence if action_name.present?
      result[:detail] ||= if action_name.blank? || confidence.nil?
        "refused"
      elsif confidence < min_confidence
        "weak_action"
      end
      result.merge!(outcome: "other", action_name:) unless result[:detail]
    end
    result
  end

  private

  def spam_assessment(result, threshold)
    return result.merge!(detail: outcome_detail || "refused") if spam_probability.nil?

    negative = spam_probability < 0.5
    verdict = negative ? "not_spam" : "spam"
    result[:verdict] = verdict unless spam_probability == 0.5
    result[:confidence] = negative ? 1 - spam_probability : spam_probability
    result[:action_confidence] = confidence unless negative
    result[:detail] ||= if spam_probability == 0.5 || result[:confidence] < threshold
      "weak_verdict"
    elsif negative
      if !negative_action_name
        "no_safe_action"
      elsif !other_concern_probability || other_concern_probability >= 0.5 ||
            1 - other_concern_probability < threshold
        "manual"
      end
    elsif !action_name || !confidence || confidence < threshold
      "action_uncertain"
    end
    return if result[:detail]

    result.merge!(outcome: verdict, action_name: negative ? negative_action_name : action_name)
  end
end

# == Schema Information
#
# Table name: ai_reviewable_suggestions
#
#  id                        :bigint           not null, primary key
#  action_name               :string
#  confidence                :float
#  custom_instructions_used  :boolean          default(FALSE), not null
#  evaluation_mode           :string           default("action"), not null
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
