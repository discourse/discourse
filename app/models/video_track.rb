# frozen_string_literal: true

class VideoTrack < ActiveRecord::Base
  enum :kind, { captions: 0, subtitles: 1, chapters: 2 }, prefix: true
  enum :source, { uploaded: 0, provider_auto: 1, discourse_ai: 2 }, prefix: true

  belongs_to :video_asset
  belongs_to :upload, optional: true

  validates :video_asset_id, presence: true
  validates :language, presence: true, length: { maximum: 16 }
  validates :label, presence: true, length: { maximum: 100 }
  validates :language, uniqueness: { scope: %i[video_asset_id kind] }

  def public_url
    return nil if video_asset.secure?

    if upload.present?
      UrlHelper.cook_url(upload.url, secure: false)
    elsif path.present?
      video_asset.public_url_for_relative_path(path)
    end
  end
end
