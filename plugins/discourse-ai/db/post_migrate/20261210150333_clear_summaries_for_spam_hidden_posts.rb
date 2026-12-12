# frozen_string_literal: true

class ClearSummariesForSpamHiddenPosts < ActiveRecord::Migration[8.1]
  def up
    # Bulk hides leave hidden_at untouched and can preserve an earlier moderation reason.
    # Action 30 records a silence and reason 3 is the new-user spam threshold.
    execute <<~SQL
      DELETE FROM ai_summaries
      WHERE target_type = 'Topic'
        AND EXISTS (
          SELECT 1 FROM posts
          WHERE posts.topic_id = ai_summaries.target_id
            AND posts.hidden
            AND (
              posts.hidden_at IS NULL OR posts.hidden_reason_id = 3
              OR EXISTS (
                SELECT 1 FROM user_histories
                WHERE target_user_id = posts.user_id AND action = 30
                  AND user_histories.created_at >= ai_summaries.updated_at
              )
            )
            AND (posts.deleted_at IS NULL OR posts.deleted_at >= ai_summaries.updated_at)
            AND (
              posts.created_at <= ai_summaries.updated_at
              OR ai_summaries.highest_target_number = 0
              OR posts.post_number <= ai_summaries.highest_target_number
              OR EXISTS (
                SELECT 1 FROM moved_posts
                WHERE old_post_id = posts.id AND old_topic_id = posts.topic_id
                  AND old_post_number <= ai_summaries.highest_target_number
              )
            )
        )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
