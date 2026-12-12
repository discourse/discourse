# frozen_string_literal: true

class ClearSummariesForSpamHiddenPosts < ActiveRecord::Migration[8.1]
  def up
    # Bulk hides leave hidden_at untouched and can preserve an earlier moderation reason.
    # Actions 30 and 60 are silences before and after clearing penalty history. Reason 3 is new-user spam.
    execute <<~SQL
      WITH hidden_posts AS NOT MATERIALIZED (
        SELECT id, topic_id, post_number, created_at, deleted_at
        FROM posts
        WHERE hidden AND (
          hidden_at IS NULL OR hidden_reason_id = 3 OR last_version_at > hidden_at
          OR EXISTS (
            SELECT 1 FROM user_histories
            WHERE target_user_id = posts.user_id AND action IN (30, 60)
          )
        )
      )
      DELETE FROM ai_summaries
      WHERE target_type = 'Topic' AND (
        EXISTS (
          SELECT 1 FROM hidden_posts p
          WHERE p.topic_id = ai_summaries.target_id
            AND (p.deleted_at IS NULL OR p.deleted_at >= ai_summaries.updated_at)
            AND (
              p.created_at <= ai_summaries.updated_at
              OR ai_summaries.highest_target_number = 0
              OR p.post_number <= ai_summaries.highest_target_number
              OR EXISTS (
                SELECT 1 FROM user_histories
                WHERE topic_id = p.topic_id AND action IN (54, 68) -- published or re-dated
                  AND user_histories.created_at >= ai_summaries.updated_at
              )
            )
        )
        OR EXISTS (
          SELECT 1 FROM moved_posts m
          JOIN hidden_posts p ON p.id = m.new_post_id
          WHERE m.old_topic_id = ai_summaries.target_id
            AND m.created_at >= ai_summaries.updated_at
            AND m.old_post_id = m.new_post_id
        )
      )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
