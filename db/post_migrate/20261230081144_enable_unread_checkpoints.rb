# frozen_string_literal: true

# The schema_migrations entry is the rollout barrier for Jobs::RefreshUnreadCheckpoint.
# Only build checkpoints after all writers know how to maintain them. This avoids
# invalidating the whole user_stats table or racing an in-flight first refresh.
class EnableUnreadCheckpoints < ActiveRecord::Migration[8.1]
  def change
  end
end
