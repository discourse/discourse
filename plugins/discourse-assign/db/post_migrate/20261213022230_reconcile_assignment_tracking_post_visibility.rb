# frozen_string_literal: true

class ReconcileAssignmentTrackingPostVisibility < ActiveRecord::Migration[8.1]
  SMALL_ACTION = 3
  WHISPER = 4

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
        AND posts.deleted_at IS NULL
        AND targets.post_type = #{WHISPER}
    SQL

    # Hidden, deleted and moved posts never get a tracking post in another
    # topic, so remove the ones created before the target lost its audience.
    execute <<~SQL
      WITH tracking_links AS MATERIALIZED (
        SELECT fields.post_id AS tracking_post_id, fields.value::bigint AS target_post_id
        FROM post_custom_fields fields
        WHERE fields.name = 'action_code_post_id'
          AND fields.value ~ '^[0-9]{1,19}$'
      )
      UPDATE posts
      SET deleted_at = NOW(), deleted_by_id = -1
      FROM tracking_links
      JOIN posts targets ON targets.id = tracking_links.target_post_id
      WHERE posts.id = tracking_links.tracking_post_id
        AND posts.post_type IN (#{SMALL_ACTION}, #{WHISPER})
        AND posts.deleted_at IS NULL
        AND (
          targets.hidden OR
          targets.deleted_at IS NOT NULL OR
          targets.topic_id <> posts.topic_id
        )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
