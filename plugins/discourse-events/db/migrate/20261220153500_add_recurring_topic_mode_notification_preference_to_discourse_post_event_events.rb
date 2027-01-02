# frozen_string_literal: true

class AddRecurringTopicModeNotificationPreferenceToDiscoursePostEventEvents < ActiveRecord::Migration[
  7.2
]
  def change
    add_column :discourse_post_event_events,
               :recurring_topic_mode_notify_on_site_default_change,
               :boolean,
               null: false,
               default: true
  end
end
