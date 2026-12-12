# frozen_string_literal: true

class RedeliveringWebhookEvent < ActiveRecord::Base
  belongs_to :web_hook_event

  APPROVAL_MAX_AGE = 8.hours

  scope :pending,
        -> do
          where(processing: false, approved_redelivery: nil).or(
            where("approved_redelivery ->> 'started' = 'false'").where(
              created_at: APPROVAL_MAX_AGE.ago..,
            ),
          )
        end
  scope :discardable_before,
        ->(cutoff) do
          where(approved_redelivery: nil, processing: false, created_at: ...cutoff)
            .or(where(approved_redelivery: nil, processing: true, updated_at: ...cutoff))
            .or(where("approved_redelivery ->> 'started' = 'false'").where(created_at: ...cutoff))
            .or(where("approved_redelivery ->> 'started' = 'true'").where(updated_at: ...cutoff))
        end

  def self.reserve(event, processing: false, approved_redelivery: nil, if_reserved: nil)
    event.with_lock do
      if (existing = find_by(web_hook_event_id: event.id))
        if_reserved&.call(existing)
        next
      end

      yield if block_given?

      create!(web_hook_event_id: event.id, processing:, approved_redelivery:)
    end
  end

  def outcome_unknown?
    started = approved_redelivery ? approved_redelivery["started"] == true : processing?
    started && updated_at < APPROVAL_MAX_AGE.ago
  end

  def self.claim_pending!
    transaction do
      redelivery = pending.order(:id).lock("FOR UPDATE SKIP LOCKED").first
      next unless redelivery

      approval = redelivery.approved_redelivery
      # don't retry after a process failure once an attempt may have reached the receiver
      redelivery.update!(processing: true, approved_redelivery: approval&.merge("started" => true))
      redelivery
    end
  end
end

# == Schema Information
#
# Table name: redelivering_webhook_events
#
#  id                  :bigint           not null, primary key
#  approved_redelivery :jsonb
#  processing          :boolean          default(FALSE), not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  web_hook_event_id   :bigint           not null
#
# Indexes
#
#  index_redelivering_webhook_events_on_web_hook_event_id  (web_hook_event_id)
#
