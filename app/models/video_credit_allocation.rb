# frozen_string_literal: true

class VideoCreditAllocation < ActiveRecord::Base
  belongs_to :video_provider

  validates :video_provider_id, presence: true, uniqueness: true
  validates :monthly_encoded_minutes, numericality: { greater_than_or_equal_to: 0 }
  validates :monthly_used_seconds, numericality: { greater_than_or_equal_to: 0 }
  validates :soft_limit_percentage, numericality: { in: 1..100 }

  def effective_used_seconds
    return 0 if last_reset_at.nil? || last_reset_at < Time.zone.now.beginning_of_month
    monthly_used_seconds
  end

  def within_quota?
    reset_if_new_month!
    return true if monthly_encoded_minutes <= 0
    monthly_used_seconds < monthly_encoded_minutes * 60
  end

  def remaining_seconds
    return nil if monthly_encoded_minutes <= 0
    [(monthly_encoded_minutes * 60) - effective_used_seconds, 0].max
  end

  def usage_percentage
    return 0.0 if monthly_encoded_minutes <= 0
    ((effective_used_seconds.to_f / (monthly_encoded_minutes * 60)) * 100).round(1)
  end

  def soft_limit_reached?
    return false if monthly_encoded_minutes <= 0
    usage_percentage >= soft_limit_percentage
  end

  def record_usage!(seconds)
    secs = seconds.to_i
    return if secs <= 0

    now = Time.zone.now
    month_start = now.beginning_of_month
    self
      .class
      .where(id: id)
      .update_all(
        [
          "monthly_used_seconds = CASE WHEN last_reset_at IS NULL OR last_reset_at < ? THEN ? ELSE monthly_used_seconds + ? END, " \
            "last_reset_at = CASE WHEN last_reset_at IS NULL OR last_reset_at < ? THEN ? ELSE last_reset_at END, " \
            "updated_at = ?",
          month_start,
          secs,
          secs,
          month_start,
          now,
          now,
        ],
      )
    reload
  end

  def reset_if_new_month!
    now = Time.zone.now
    updated =
      self
        .class
        .where(id: id)
        .where("last_reset_at IS NULL OR last_reset_at < ?", now.beginning_of_month)
        .update_all(monthly_used_seconds: 0, last_reset_at: now, updated_at: now)
    reload if updated > 0
  end
end

# == Schema Information
#
# Table name: video_credit_allocations
#
#  id                      :bigint           not null, primary key
#  last_reset_at           :datetime
#  monthly_encoded_minutes :integer          default(0), not null
#  monthly_used_seconds    :integer          default(0), not null
#  soft_limit_percentage   :integer          default(80), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  video_provider_id       :bigint           not null
#
# Indexes
#
#  index_video_credit_allocations_on_video_provider_id  (video_provider_id) UNIQUE
#
