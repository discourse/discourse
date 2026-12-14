# frozen_string_literal: true

module Jobs
  class DeleteVideoAssetStorage < ::Jobs::Base
    class DeleteFailed < StandardError
    end

    RECHECK_MIGRATED_VIDEO_AFTER = 30.minutes
    MAX_RECHECKS_OF_MIGRATED_VIDEO = 48

    sidekiq_options queue: "low"

    def execute(args)
      return if kept_for_migrated_video?(args)
      return if still_referenced_by_active_asset?(args)

      provider = VideoProvider.find_by(id: args[:video_provider_id])
      if provider.present?
        deleted =
          provider.adapter_instance.delete_remote(
            storage_prefix: args[:storage_prefix],
            external_asset_id: args[:external_asset_id],
            external_upload_id: args[:external_upload_id],
          )
        # The video's records are gone by now, so only another run of this job can still
        # remove what its provider keeps, and bills for.
        raise DeleteFailed, "Video provider #{provider.id} did not delete a video" if !deleted
      elsif args[:storage_prefix].present?
        VideoPlatform::Adapters::BaseAdapter.new(nil).delete_storage_prefix(args[:storage_prefix])
      end

      if args[:poster_upload_id].present?
        poster = Upload.find_by(id: args[:poster_upload_id])
        poster.destroy if poster.present? && !UploadReference.exists?(upload_id: poster.id)
      end
    end

    private

    # What the provider a video left still has is its only encoded copy until the new
    # provider has it ready. A video the new provider fails goes back to that copy.
    def kept_for_migrated_video?(args)
      return false if args[:migrated_video_asset_id].blank?

      asset = VideoAsset.find_by(id: args[:migrated_video_asset_id])
      if asset.blank? || asset.video_provider_id != args[:migrated_to_provider_id] ||
           asset.state_ready?
        return false
      end

      rechecks = args[:rechecks].to_i
      if asset.state_failed? || rechecks >= MAX_RECHECKS_OF_MIGRATED_VIDEO
        return_to_previous_provider(asset, args)
      else
        Jobs.enqueue_in(
          RECHECK_MIGRATED_VIDEO_AFTER,
          :delete_video_asset_storage,
          args.to_h.symbolize_keys.except(:current_site_id).merge(rechecks: rechecks + 1),
        )
      end
      true
    end

    def still_referenced_by_active_asset?(args)
      active = VideoAsset.where.not(state: VideoAsset.states.values_at(:failed, :deleted))
      if args[:external_asset_id].present? &&
           active.exists?(
             video_provider_id: args[:video_provider_id],
             external_asset_id: args[:external_asset_id],
           )
        return true
      end
      if args[:storage_prefix].present? && active.exists?(storage_prefix: args[:storage_prefix])
        return true
      end
      false
    end

    def return_to_previous_provider(asset, args)
      failed_copy = {
        video_provider_id: asset.video_provider_id,
        storage_prefix: asset.storage_prefix,
        external_asset_id: asset.external_asset_id,
      }

      asset.update!(
        args[:previous].to_h.symbolize_keys.merge(
          video_provider_id: args[:video_provider_id],
          error_code: nil,
          error_message: nil,
        ),
      )
      asset.publish_status_update!

      if failed_copy[:storage_prefix].present? || failed_copy[:external_asset_id].present?
        Jobs.enqueue(:delete_video_asset_storage, failed_copy)
      end
    end
  end
end
