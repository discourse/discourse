# frozen_string_literal: true
class AddRegistrationNotifyToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_post_event_events,
               :registration_notify,
               :boolean,
               default: true,
               null: false
  end
end
