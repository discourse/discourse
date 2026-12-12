# frozen_string_literal: true

module Jobs
  # Has a video's provider restrict or open playback to match the video's upload. A video
  # left open at its provider can be played by anyone who has its address.
  class SyncVideoAssetSecurity < ::Jobs::Base
    class SyncFailed < StandardError
    end

    def execute(args)
      asset = VideoAsset.includes(:upload, :video_provider).find_by(id: args[:video_asset_id])
      return if asset.blank? || asset.state_deleted?

      synced = asset.adapter_instance.sync_security(asset, secure: asset.secure?)
      raise SyncFailed, "Video provider did not update video asset #{asset.id}" if !synced
    end
  end
end
