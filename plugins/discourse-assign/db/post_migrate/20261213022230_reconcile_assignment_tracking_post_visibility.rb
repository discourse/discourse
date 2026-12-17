# frozen_string_literal: true

class ReconcileAssignmentTrackingPostVisibility < ActiveRecord::Migration[8.1]
  SMALL_ACTION = 3
  WHISPER = 4
  REDACTED_CUSTOM_FIELDS = "('action_code_post_id', 'action_code_path', 'action_code_who')"

  def up
    # Tracking posts created for a whisper can only be read by whisperers.
    execute <<~SQL
      WITH tracking_links AS MATERIALIZED (
        SELECT fields.post_id AS tracking_post_id, fields.value::bigint AS target_post_id
        FROM post_custom_fields fields
        WHERE fields.name = 'action_code_post_id'
          AND fields.value ~ '^[0-9]{1,19}$'
      )
      UPDATE posts
      SET post_type = #{WHISPER}, updated_at = NOW()
      FROM tracking_links
      JOIN posts targets ON targets.id = tracking_links.target_post_id
      WHERE posts.id = tracking_links.tracking_post_id
        AND posts.post_type = #{SMALL_ACTION}
        AND targets.post_type = #{WHISPER}
    SQL

    # Hidden, deleted and moved targets can leave tracking posts readable by
    # audiences that cannot see the target (including deleted posts for
    # category moderators), so redact them and their assignment fields,
    # including rows that were already trashed.
    execute <<~SQL
      WITH tracking_links AS MATERIALIZED (
        SELECT fields.post_id AS tracking_post_id, fields.value::bigint AS target_post_id
        FROM post_custom_fields fields
        WHERE fields.name = 'action_code_post_id'
          AND fields.value ~ '^[0-9]{1,19}$'
      )
      UPDATE posts
      SET raw = '',
          cooked = '',
          action_code = NULL,
          deleted_at = COALESCE(posts.deleted_at, NOW()),
          deleted_by_id = COALESCE(posts.deleted_by_id, -1),
          updated_at = NOW()
      FROM tracking_links
      JOIN posts targets ON targets.id = tracking_links.target_post_id
      WHERE posts.id = tracking_links.tracking_post_id
        AND posts.post_type IN (#{SMALL_ACTION}, #{WHISPER})
        AND (
          targets.hidden OR
          targets.deleted_at IS NOT NULL OR
          targets.topic_id <> posts.topic_id
        )
    SQL

    execute <<~SQL
      WITH tracking_links AS MATERIALIZED (
        SELECT fields.post_id AS tracking_post_id, fields.value::bigint AS target_post_id
        FROM post_custom_fields fields
        WHERE fields.name = 'action_code_post_id'
          AND fields.value ~ '^[0-9]{1,19}$'
      )
      DELETE FROM topic_links
      WHERE post_id IN (
        SELECT tracking_links.tracking_post_id
        FROM tracking_links
        JOIN posts tracking_posts ON tracking_posts.id = tracking_links.tracking_post_id
        JOIN posts targets ON targets.id = tracking_links.target_post_id
        WHERE tracking_posts.post_type IN (#{SMALL_ACTION}, #{WHISPER})
          AND (
            targets.hidden OR
            targets.deleted_at IS NOT NULL OR
            targets.topic_id <> tracking_posts.topic_id
          )
      )
    SQL

    execute <<~SQL
      WITH tracking_links AS MATERIALIZED (
        SELECT fields.post_id AS tracking_post_id, fields.value::bigint AS target_post_id
        FROM post_custom_fields fields
        WHERE fields.name = 'action_code_post_id'
          AND fields.value ~ '^[0-9]{1,19}$'
      )
      DELETE FROM post_custom_fields
      WHERE name IN #{REDACTED_CUSTOM_FIELDS}
        AND post_id IN (
          SELECT tracking_links.tracking_post_id
          FROM tracking_links
          JOIN posts tracking_posts ON tracking_posts.id = tracking_links.tracking_post_id
          JOIN posts targets ON targets.id = tracking_links.target_post_id
          WHERE tracking_posts.post_type IN (#{SMALL_ACTION}, #{WHISPER})
            AND (
              targets.hidden OR
              targets.deleted_at IS NOT NULL OR
              targets.topic_id <> tracking_posts.topic_id
            )
        )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
