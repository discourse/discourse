# frozen_string_literal: true
class AddReportSkippedToEventRegistrations < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_event_registrations,
               :report_skipped,
               :boolean,
               default: false,
               null: false
  end
end
