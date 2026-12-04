# frozen_string_literal: true

class VideoTrack < ActiveRecord::Base
  enum :kind, { captions: 0, subtitles: 1, chapters: 2 }, prefix: true
  enum :source, { uploaded: 0, provider_auto: 1, machine_generated: 2 }, prefix: true

  belongs_to :video_asset
  belongs_to :upload, optional: true

  validates :video_asset_id, presence: true
  validates :language, presence: true, length: { maximum: 16 }
  validates :label, presence: true, length: { maximum: 100 }
  validates :language, uniqueness: { scope: %i[video_asset_id kind] }

  # Always an address on the site: a browser refuses a track from another origin, such as
  # a bucket or a CDN, unless the video itself is loaded with CORS.
  def public_url
    return nil if video_asset.secure?

    "#{Discourse.base_url}/videos/#{video_asset.token}/tracks/#{id}"
  end

  def content
    if upload.present?
      uploaded_content
    elsif path.present?
      video_asset.adapter_instance.read_storage_object(video_asset.storage_object_path(path))
    end
  end

  private

  # The store finds the file by its stored address, which on a multisite names the site.
  def uploaded_content
    path = Discourse.store.download(upload)
    File.binread(path) if path
  end
end

# == Schema Information
#
# Table name: video_tracks
#
#  id              :bigint           not null, primary key
#  kind            :integer          default("captions"), not null
#  label           :string(100)      not null
#  language        :string(16)       not null
#  path            :string
#  source          :integer          default("uploaded"), not null
#  transcript_text :text
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  upload_id       :bigint
#  video_asset_id  :bigint           not null
#
# Indexes
#
#  idx_video_tracks_unique_lang          (video_asset_id,kind,language) UNIQUE
#  index_video_tracks_on_upload_id       (upload_id)
#  index_video_tracks_on_video_asset_id  (video_asset_id)
#
