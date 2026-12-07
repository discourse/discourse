# frozen_string_literal: true
class AddRegistrationSummaryPendingToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_post_event_events,
               :registration_summary_pending,
               :boolean,
               null: false,
               default: false
  end
end
