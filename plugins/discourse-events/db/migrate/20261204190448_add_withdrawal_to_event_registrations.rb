# frozen_string_literal: true
class AddWithdrawalToEventRegistrations < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_event_registrations, :withdrawn_at, :datetime
    add_column :discourse_event_registrations, :withdrawal_post_id, :bigint
    add_index :discourse_event_registrations,
              :event_id,
              name: "idx_unreported_event_registration_withdrawals",
              where: "withdrawn_at IS NOT NULL AND withdrawal_post_id IS NULL"
  end
end
