# frozen_string_literal: true

module Jobs
  class DeleteVideoAssetStorage < ::Jobs::Base
    sidekiq_options queue: "low", concurrency: 5

    def execute(args)
      provider = VideoProvider.find_by(id: args[:video_provider_id])
      if provider.present?
        provider.adapter_instance.delete_remote(
          storage_prefix: args[:storage_prefix],
          external_asset_id: args[:external_asset_id],
          external_upload_id: args[:external_upload_id],
        )
      elsif args[:storage_prefix].present?
        VideoPlatform::Adapters::BaseAdapter.new(nil).delete_storage_prefix(args[:storage_prefix])
      end

      if args[:poster_upload_id].present?
        poster = Upload.find_by(id: args[:poster_upload_id])
        poster.destroy if poster.present? && !UploadReference.exists?(upload_id: poster.id)
      end
    rescue => e
      Discourse.warn_exception(
        e,
        message: "DeleteVideoAssetStorage failed",
        env: {
          video_provider_id: args[:video_provider_id],
          storage_prefix: args[:storage_prefix],
          external_asset_id: args[:external_asset_id],
        },
      )
    end
  end
end
