# frozen_string_literal: true

class VideoUsageEvent < ActiveRecord::Base
  enum :event_type, { encode: 0, backup: 1, migration: 2 }, prefix: true

  belongs_to :video_provider
  belongs_to :video_asset, optional: true
  belongs_to :user, optional: true

  validates :video_provider_id, presence: true
  validates :duration_seconds, numericality: { greater_than_or_equal_to: 0 }
  validates :output_bytes, numericality: { greater_than_or_equal_to: 0 }
end
