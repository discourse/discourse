# frozen_string_literal: true

class VideoTrack < ActiveRecord::Base
  MAX_TRACKS_PER_ASSET = 50

  enum :kind, { captions: 0, subtitles: 1, chapters: 2 }, prefix: true
  enum :source, { uploaded: 0, provider_auto: 1, machine_generated: 2 }, prefix: true

  belongs_to :video_asset
  belongs_to :upload, optional: true

  validates :video_asset_id, presence: true
  validates :language, presence: true, length: { maximum: 16 }
  validates :label, presence: true, length: { maximum: 100 }
  validates :language, uniqueness: { scope: %i[video_asset_id kind] }
  validate :validate_track_count_limit, on: :create

  after_destroy :release_upload
  after_save :hold_upload, if: :saved_change_to_upload_id?

  # Always an address on the site: a browser refuses a track from another origin, such as
  # a bucket or a CDN, unless the video itself is loaded with CORS.
  def public_url
    "#{Discourse.base_url}/videos/#{video_asset.token}/tracks/#{id}"
  end

  def content
    raw =
      if upload.present?
        uploaded_content
      elsif path.present?
        video_asset.adapter_instance.read_storage_object(video_asset.storage_object_path(path))
      end
    raw&.dup&.force_encoding(Encoding::UTF_8)
  end

  private

  def validate_track_count_limit
    return if video_asset.blank?
    if video_asset.video_tracks.count >= MAX_TRACKS_PER_ASSET
      errors.add(
        :base,
        I18n.t("video_platform.errors.too_many_tracks", count: MAX_TRACKS_PER_ASSET),
      )
    end
  end

  # An uploaded track is an upload no post refers to. Its tie to the video's upload is
  # what keeps it, and nothing else removes that tie.
  def hold_upload
    release_upload(upload_id_before_last_save)
    return if upload_id.blank?

    now = Time.zone.now
    UploadReference.insert_all(
      [
        {
          upload_id: upload_id,
          target_type: "Upload",
          target_id: video_asset.upload_id,
          created_at: now,
          updated_at: now,
        },
      ],
    )
  end

  def release_upload(released_upload_id = upload_id)
    return if released_upload_id.blank?
    # Two tracks given the same file share one upload.
    return if video_asset.video_tracks.where(upload_id: released_upload_id).where.not(id:).exists?

    UploadReference.where(
      upload_id: released_upload_id,
      target_type: "Upload",
      target_id: video_asset.upload_id,
    ).delete_all
  end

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
