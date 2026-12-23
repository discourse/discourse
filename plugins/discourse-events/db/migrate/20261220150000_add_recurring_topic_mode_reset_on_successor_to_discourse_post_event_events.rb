# frozen_string_literal: true

class AddRecurringTopicModeResetOnSuccessorToDiscoursePostEventEvents < ActiveRecord::Migration[7.2]
  def change
    add_column :discourse_post_event_events,
               :recurring_topic_mode_reset_on_successor,
               :boolean,
               null: false,
               default: false
  end
end
