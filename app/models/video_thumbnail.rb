# frozen_string_literal: true

class VideoThumbnail < ActiveRecord::Base
  belongs_to :upload
  belongs_to :thumbnail_upload, class_name: "Upload"

  def self.link(thumbnail_upload)
    video =
      Upload.find_by(
        sha1: File.basename(thumbnail_upload.original_filename, ".*"),
        user_id: thumbnail_upload.user_id,
      )
    return if video.nil? || FileHelper.supported_video.exclude?(video.extension&.downcase)

    insert({ upload_id: video.id, thumbnail_upload_id: thumbnail_upload.id }, unique_by: :upload_id)
  end

  def self.by_video_sha1(video_sha1s)
    Upload
      .joins("JOIN video_thumbnails ON video_thumbnails.thumbnail_upload_id = uploads.id")
      .joins("JOIN uploads videos ON videos.id = video_thumbnails.upload_id")
      .where(videos: { sha1: video_sha1s })
      .select("uploads.*", "videos.sha1 AS video_sha1")
      .index_by(&:video_sha1)
  end

  def self.for_video(video)
    Upload.find_by(id: where(upload_id: video.id).select(:thumbnail_upload_id))
  end

  def self.remove_upload(upload_id)
    where(upload_id:).or(where(thumbnail_upload_id: upload_id)).delete_all
  end
end

# == Schema Information
#
# Table name: video_thumbnails
#
#  id                  :bigint           not null, primary key
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  thumbnail_upload_id :integer          not null
#  upload_id           :integer          not null
#
# Indexes
#
#  index_video_thumbnails_on_thumbnail_upload_id  (thumbnail_upload_id) UNIQUE
#  index_video_thumbnails_on_upload_id            (upload_id) UNIQUE
#
