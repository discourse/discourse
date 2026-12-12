# frozen_string_literal: true

class ClearSummariesForSpamHiddenPosts < ActiveRecord::Migration[8.1]
  def up
    # Reason 3 is new_user_spam_threshold_reached.
    execute <<~SQL
      DELETE FROM ai_summaries
      WHERE target_type = 'Topic' AND target_id IN (
        SELECT topic_id FROM posts WHERE hidden AND hidden_reason_id = 3
      )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
