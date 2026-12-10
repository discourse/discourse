# frozen_string_literal: true
class IndexPendingRegistrationSummaries < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    down
    add_index :discourse_post_event_events,
              :id,
              name: "idx_events_with_pending_registration_summary",
              where: "registration_summary_pending",
              algorithm: :concurrently
  end

  def down
    remove_index :discourse_post_event_events,
                 name: "idx_events_with_pending_registration_summary",
                 if_exists: true,
                 algorithm: :concurrently
  end
end
