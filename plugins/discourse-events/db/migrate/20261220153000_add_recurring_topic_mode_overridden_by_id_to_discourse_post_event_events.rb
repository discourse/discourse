# frozen_string_literal: true

class AddRecurringTopicModeOverriddenByIdToDiscoursePostEventEvents < ActiveRecord::Migration[7.2]
  def change
    add_column :discourse_post_event_events, :recurring_topic_mode_overridden_by_id, :bigint
    add_index :discourse_post_event_events, :recurring_topic_mode_overridden_by_id
  end
end
