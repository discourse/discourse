# frozen_string_literal: true

class CreateEventOccurrenceResponses < ActiveRecord::Migration[8.1]
  def change
    create_table :discourse_event_occurrence_responses do |t|
      t.bigint :invitee_id, null: false
      t.datetime :starts_at, null: false
      t.integer :status, null: false
      t.index %i[invitee_id starts_at], unique: true
      t.foreign_key :discourse_post_event_invitees, column: :invitee_id, on_delete: :cascade
    end
  end
end
