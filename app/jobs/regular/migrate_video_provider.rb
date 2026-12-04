# frozen_string_literal: true

module Jobs
  # Migrates existing VideoAssets from one VideoProvider to another in batches.
  # Preserves canonical Upload rows and post cooked HTML (zero rebakes).
  class MigrateVideoProvider < ::Jobs::Base
    sidekiq_options queue: "low", concurrency: 1

    DEFAULT_BATCH_SIZE = 25

    def execute(args)
      source_provider = VideoProvider.find_by(id: args[:source_provider_id])
      target_provider = VideoProvider.find_by(id: args[:target_provider_id])
      return if source_provider.blank? || target_provider.blank? || !target_provider.enabled?
      return if source_provider.id == target_provider.id

      batch_size = (args[:batch_size] || DEFAULT_BATCH_SIZE).to_i.clamp(1, 200)
      after_id = args[:after_id].to_i

      assets =
        VideoAsset
          .includes(:upload)
          .where(video_provider_id: source_provider.id)
          .where("id > ?", after_id)
          .where.not(state: VideoAsset.states[:deleted])
          .order(:id)
          .limit(batch_size)
          .to_a

      return if assets.empty?

      assets.each do |asset|
        upload = asset.upload
        next if upload.blank? || upload.url.blank? || asset.source_pruned_at.present?
        # Stays with the provider that keeps it private.
        next if asset.secure? && !target_provider.adapter_instance.protects_playback?

        old_prefix = asset.storage_prefix
        old_external_id = asset.external_asset_id

        asset.update!(
          video_provider_id: target_provider.id,
          state: :queued,
          progress_percent: 0,
          storage_prefix: nil,
          external_job_id: nil,
          external_asset_id: nil,
          external_playback_id: nil,
          manifest_path: nil,
          dash_manifest_path: nil,
          fallback_mp4_path: nil,
          storyboard_vtt_path: nil,
          error_code: nil,
          error_message: nil,
          completed_at: nil,
        )

        Jobs.enqueue(:process_video_asset, video_asset_id: asset.id)

        if old_prefix.present? || old_external_id.present?
          Jobs.enqueue_in(
            1.hour,
            :delete_video_asset_storage,
            video_provider_id: source_provider.id,
            storage_prefix: old_prefix,
            external_asset_id: old_external_id,
          )
        end
      end

      if assets.size == batch_size
        Jobs.enqueue_in(
          30.seconds,
          :migrate_video_provider,
          source_provider_id: source_provider.id,
          target_provider_id: target_provider.id,
          batch_size: batch_size,
          after_id: assets.last.id,
        )
      end
    end
  end
end
