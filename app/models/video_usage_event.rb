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

# == Schema Information
#
# Table name: video_usage_events
#
#  id                :bigint           not null, primary key
#  duration_seconds  :integer          default(0), not null
#  event_type        :integer          default("encode"), not null
#  output_bytes      :bigint           default(0), not null
#  created_at        :datetime         not null
#  user_id           :integer
#  video_asset_id    :bigint
#  video_provider_id :bigint           not null
#
# Indexes
#
#  index_video_usage_events_on_video_asset_id                    (video_asset_id)
#  index_video_usage_events_on_video_provider_id_and_created_at  (video_provider_id,created_at)
#
