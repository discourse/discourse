# frozen_string_literal: true

class AddRecurringTopicModeToDiscoursePostEventEvents < ActiveRecord::Migration[7.2]
  def change
    add_column :discourse_post_event_events, :recurring_topic_mode, :string
  end
end
