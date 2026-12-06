# frozen_string_literal: true

class PreserveEventOccurrenceAttendance < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_calendar_post_event_dates,
               :attendance_recorded,
               :boolean,
               default: false,
               null: false

    create_table :discourse_event_attendance_history, primary_key: %i[event_date_id user_id] do |t|
      t.bigint :event_date_id, null: false
      t.integer :user_id, null: false
      t.integer :status, null: false
      t.index :user_id
      t.foreign_key :discourse_calendar_post_event_dates,
                    column: :event_date_id,
                    on_delete: :cascade
      t.foreign_key :users, on_delete: :cascade
    end
  end
end
