# frozen_string_literal: true

class VideoAssetSerializer < ApplicationSerializer
  attributes :token,
             :upload_id,
             :state,
             :progress_percent,
             :width,
             :height,
             :aspect_ratio,
             :duration_ms,
             :frame_rate,
             :has_audio,
             :blurhash,
             :secure,
             :renditions,
             :error_code,
             :source_pruned,
             :original_playable,
             :manifest_url,
             :poster_url,
             :storyboard_url,
             :fallback_mp4_url,
             :upload_sha1,
             :upload_short_url,
             :upload_short_path

  has_many :video_tracks,
           serializer: VideoTrackSerializer,
           root: false,
           embed: :objects,
           key: :tracks

  def secure
    object.signed_playback?
  end

  def source_pruned
    object.source_pruned_at.present?
  end

  def original_playable
    object.original_playable?
  end

  def manifest_url
    object.public_manifest_url
  end

  def poster_url
    object.public_poster_url
  end

  def storyboard_url
    object.public_storyboard_url
  end

  def fallback_mp4_url
    object.public_fallback_mp4_url
  end

  def upload_sha1
    object.upload&.sha1
  end

  def upload_short_url
    object.upload&.short_url
  end

  def upload_short_path
    object.upload&.short_path
  end

  def include_manifest_url?
    shows_public_files?
  end

  def include_storyboard_url?
    shows_public_files? && object.public_storyboard_url.present?
  end

  def include_fallback_mp4_url?
    shows_public_files? && object.public_fallback_mp4_url.present?
  end

  def shows_public_files?
    return false if object.signed_playback? || !object.state_ready?

    !object.files_withheld_from_visitors? || scope&.authenticated?
  end

  def include_video_tracks?
    !object.secure? && object.state_ready?
  end
end
