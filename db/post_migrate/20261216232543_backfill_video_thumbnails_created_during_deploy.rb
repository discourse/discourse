# frozen_string_literal: true

class BackfillVideoThumbnailsCreatedDuringDeploy < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  BATCH_SIZE = 100_000

  def up
    min_id, max_id = DB.query_single("SELECT MIN(id), MAX(id) FROM uploads")
    return if max_id.nil?

    max_id.step(min_id, -BATCH_SIZE) do |end_id|
      DB.exec(<<~SQL, start_id: end_id - BATCH_SIZE, end_id:)
        INSERT INTO video_thumbnails (upload_id, thumbnail_upload_id, created_at, updated_at)
        SELECT DISTINCT ON (videos.id) videos.id, thumbnails.id, NOW(), NOW()
        FROM uploads thumbnails
        JOIN uploads videos
          ON videos.sha1 = SUBSTRING(thumbnails.original_filename FROM '^([0-9a-f]{40})[.]')
        WHERE thumbnails.id > :start_id
          AND thumbnails.id <= :end_id
          AND thumbnails.original_filename ~ '^[0-9a-f]{40}[.]'
          AND LOWER(videos.extension) IN ('mov', 'mp4', 'webm', 'ogv', 'm4v', '3gp', 'avi', 'mpeg')
          AND videos.id <> thumbnails.id
        ORDER BY videos.id, thumbnails.id DESC
        ON CONFLICT DO NOTHING
      SQL
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
