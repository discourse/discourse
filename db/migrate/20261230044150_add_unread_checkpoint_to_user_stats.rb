# frozen_string_literal: true

class AddUnreadCheckpointToUserStats < ActiveRecord::Migration[8.1]
  def change
    add_column :user_stats, :unread_checkpoint_at, :datetime
    add_column :user_stats, :unread_checkpoint_refreshed_at, :datetime
    add_column :user_stats, :historical_unread_topic_ids, :integer, array: true
  end
end
