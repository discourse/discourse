# frozen_string_literal: true

module Jobs
  # Enforces configurable per-provider source video retention policies:
  # - keep_forever: do nothing
  # - archive_after_days: tag source object in S3 for IA/Glacier lifecycle transition
  # - delete_after_days: remove raw source bytes from FileStore while preserving Upload anchor
  class EnforceVideoRetention < ::Jobs::Scheduled
    every 1.day

    def execute(_args)
      return unless SiteSetting.video_platform_enabled?

      VideoProvider
        .where(
          source_retention_policy: [
            VideoProvider.source_retention_policies[:archive_after_days],
            VideoProvider.source_retention_policies[:delete_after_days],
          ],
        )
        .find_each { |provider| enforce_for_provider(provider) }
    end

    private

    def enforce_for_provider(provider)
      days = provider.source_retention_days.to_i
      cutoff = days.days.ago
      adapter = provider.adapter_instance

      scope =
        VideoAsset
          .includes(:upload, :poster_upload, :video_provider)
          .eligible_for_retention
          .where(video_provider_id: provider.id)
          .where("completed_at <= ?", cutoff)

      scope = scope.where(source_archived_at: nil) if provider.retention_archive_after_days?

      scope.find_each do |asset|
        next unless verified_playable_outputs?(asset, adapter)

        if provider.retention_archive_after_days?
          if adapter.archive_source_upload(asset.upload)
            asset.update!(source_archived_at: Time.zone.now)
          end
        elsif provider.retention_delete_after_days?
          if adapter.prune_source_upload(asset.upload)
            asset.update!(source_pruned_at: Time.zone.now)
          end
        end
      end
    end

    def verified_playable_outputs?(asset, adapter)
      return false if asset.upload.blank? || asset.upload.url.blank?
      return false if asset.manifest_path.blank?

      if asset.video_provider.storage_mode_discourse_store?
        unless adapter.storage_object_exists?(asset.storage_object_path(asset.manifest_path))
          return false
        end
      end

      true
    end
  end
end
