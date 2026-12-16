# frozen_string_literal: true

class CreateVideoThumbnails < ActiveRecord::Migration[8.1]
  def change
    create_table :video_thumbnails do |t|
      t.integer :upload_id, null: false
      t.integer :thumbnail_upload_id, null: false
      t.timestamps
    end

    add_index :video_thumbnails, %i[upload_id thumbnail_upload_id], unique: true
    add_index :video_thumbnails, :thumbnail_upload_id
  end
end
