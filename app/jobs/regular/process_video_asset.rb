# frozen_string_literal: true

module Jobs
  class ProcessVideoAsset < ::Jobs::Base
    sidekiq_options queue: "low", concurrency: 5

    MAX_URL_WAIT_RETRIES = 8
    URL_WAIT_DELAY = 15.seconds
    LONGEST_URL_WAIT_DELAY = 15.minutes
    INITIAL_POLL_DELAY = 30.seconds
    MAX_SUBMIT_RETRIES = 3

    def execute(args)
      asset = VideoAsset.includes(:upload, :video_provider).find_by(id: args[:video_asset_id])
      return if asset.blank? || asset.state_ready? || asset.state_deleted?
      return if being_encoded?(asset)

      upload = asset.upload
      provider = asset.video_provider
      return if upload.blank? || provider.blank? || !provider.enabled?

      if provider.storage_mode_discourse_store? && upload.url.blank?
        retry_count = args[:retry_count].to_i
        if retry_count < MAX_URL_WAIT_RETRIES
          # The upload exists before its file is in the store, which takes a large video
          # minutes to get to.
          Jobs.enqueue_in(
            [URL_WAIT_DELAY * 2**retry_count, LONGEST_URL_WAIT_DELAY].min,
            :process_video_asset,
            args.merge(retry_count: retry_count + 1),
          )
        else
          asset.update!(
            state: :failed,
            error_code: "missing_source_url",
            error_message: "Upload URL remained blank after #{MAX_URL_WAIT_RETRIES} retries",
          )
          asset.publish_status_update!
        end
        return
      end

      unless provider.within_credit_quota?
        asset.update!(
          state: :failed,
          error_code: "quota_exceeded",
          error_message: "Monthly video encoding credit allowance exceeded",
        )
        asset.publish_status_update!
        return
      end

      # A copy of it at the provider could be played by anyone who has its address.
      if asset.secure? && !provider.adapter_instance.protects_playback?
        asset.update!(
          state: :failed,
          error_code: "secure_playback_not_configured",
          error_message: I18n.t("video_platform.errors.secure_playback_not_configured"),
        )
        asset.publish_status_update!
        return
      end

      asset.increment!(:attempts)
      submitted = provider.adapter_instance.submit(asset)

      if submitted
        Jobs.enqueue_in(
          INITIAL_POLL_DELAY,
          :poll_video_asset_status,
          video_asset_id: asset.id,
          attempt: 1,
        )
      end
    rescue VideoPlatform::Adapters::BaseAdapter::TemporaryFailure => e
      submit_retries = args[:submit_retries].to_i
      if submit_retries < MAX_SUBMIT_RETRIES
        Jobs.enqueue_in(
          (2**submit_retries).minutes,
          :process_video_asset,
          video_asset_id: asset.id,
          submit_retries: submit_retries + 1,
        )
      else
        asset.update!(state: :failed, error_code: "provider_unavailable", error_message: e.message)
        asset.publish_status_update!
      end
    rescue => e
      Discourse.warn_exception(
        e,
        message: "ProcessVideoAsset failed for asset #{args[:video_asset_id]}",
        env: {
          video_asset_id: args[:video_asset_id],
        },
      )
      if asset&.persisted? && !asset.state_ready?
        asset.update!(state: :failed, error_code: "submit_exception", error_message: e.message)
        asset.publish_status_update!
      end
    end

    private

    # Some providers name what they make of a video as a job, others as a video of theirs.
    def being_encoded?(asset)
      (asset.state_probing? || asset.state_processing?) &&
        (asset.external_job_id.present? || asset.external_asset_id.present?)
    end
  end
end
