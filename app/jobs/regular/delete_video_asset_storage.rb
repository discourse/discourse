# frozen_string_literal: true

module Jobs
  class DeleteVideoAssetStorage < ::Jobs::Base
    class DeleteFailed < StandardError
    end

    sidekiq_options queue: "low", concurrency: 5

    def execute(args)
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
  end
end
