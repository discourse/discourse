# frozen_string_literal: true

class ClearSummariesForSpamHiddenPosts < ActiveRecord::Migration[8.1]
  def up
    # A bulk hide can preserve the reason from an earlier moderation action.
    execute <<~SQL
      DELETE FROM ai_summaries
      WHERE target_type = 'Topic'
        AND EXISTS (
          SELECT 1 FROM posts
          WHERE posts.topic_id = ai_summaries.target_id
            AND posts.hidden
            AND (posts.deleted_at IS NULL OR posts.deleted_at >= ai_summaries.updated_at)
            AND (
              posts.created_at <= ai_summaries.updated_at
              OR ai_summaries.highest_target_number = 0
              OR posts.post_number <= ai_summaries.highest_target_number
            )
        )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
