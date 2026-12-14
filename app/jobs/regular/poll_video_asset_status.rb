# frozen_string_literal: true

module Jobs
  class PollVideoAssetStatus < ::Jobs::Base
    sidekiq_options queue: "low"

    MAX_ATTEMPTS = 60
    MAX_BACKOFF_SECONDS = 300
    STALE_TIMEOUT = 4.hours

    def execute(args)
      asset = VideoAsset.includes(:upload, :video_provider).find_by(id: args[:video_asset_id])
      return if asset.blank? || asset.state_ready? || asset.state_failed? || asset.state_deleted?

      attempt = args[:attempt].to_i

      if attempt >= MAX_ATTEMPTS ||
           (asset.started_at.present? && asset.started_at < STALE_TIMEOUT.ago)
        asset.update!(
          state: :failed,
          error_code: "processing_timeout",
          error_message: "Video processing timed out before completion",
        )
        asset.publish_status_update!
        return
      end

      result = asset.adapter_instance.poll_status(asset)
      case result[:state]
      when :ready
        # Adapter already finalized if needed; ensure state is ready
        if !asset.reload.state_ready?
          asset.update!(state: :ready, progress_percent: 100, completed_at: Time.zone.now)
          asset.publish_status_update!
        end
      when :failed
        return if asset.reload.state_ready? || asset.state_failed? || asset.state_deleted?
        asset.update!(
          state: :failed,
          error_code: result[:error_code].presence || "transcode_failed",
          error_message: result[:error_message],
        )
        asset.publish_status_update!
      else
        return if asset.reload.state_ready? || asset.state_failed? || asset.state_deleted?
        if result[:progress_percent].present? &&
             result[:progress_percent].to_i != asset.progress_percent
          asset.update!(
            state: result[:state] == :probing ? :probing : :processing,
            progress_percent: result[:progress_percent].to_i.clamp(0, 99),
          )
          asset.publish_status_update!
        end

        delay = [15 * (1.25**attempt), MAX_BACKOFF_SECONDS].min.round.seconds
        Jobs.enqueue_in(
          delay,
          :poll_video_asset_status,
          video_asset_id: asset.id,
          attempt: attempt + 1,
        )
      end
    end
  end
end
