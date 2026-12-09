# frozen_string_literal: true

class AddScheduleHistoryToPostEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_post_event_events, :schedule_history, :jsonb, null: false, default: []
  end
end
