# frozen_string_literal: true

RSpec.describe VideoPlatform do
  fab!(:user)

  before do
    extensions = SiteSetting.authorized_extensions.split("|")
    SiteSetting.authorized_extensions = (extensions | %w[mp4 mov]).join("|")
    SiteSetting.video_platform_enabled = true
  end

  describe Jobs::EnforceVideoRetention do
    it "prunes raw source files after retention window while keeping canonical Upload anchor intact" do
      provider =
        VideoProvider.create!(
          name: "Prune Provider",
          adapter: "remote_transcoder",
          source_retention_policy: :delete_after_days,
          source_retention_days: 7,
        )

      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :ready,
          manifest_path: "master.m3u8",
          completed_at: 10.days.ago,
        )
      asset.update!(storage_prefix: provider.adapter_instance.storage_prefix_for(asset))
      provider.adapter_instance.write_local_storage_object(
        asset.storage_object_path("master.m3u8"),
        StringIO.new("#EXTM3U\n"),
      )

      FileStore::LocalStore.any_instance.expects(:remove_upload).with(upload).once

      described_class.new.execute({})

      expect(asset.reload.source_pruned_at).to be_present
      expect(Upload.exists?(upload.id)).to eq(true)
    ensure
      if asset&.storage_prefix.present?
        provider.adapter_instance.delete_storage_prefix(asset.storage_prefix)
      end
    end
  end

  describe Jobs::PollVideoAssetStatus do
    it "marks stale processing jobs failed after timeout" do
      provider = VideoProvider.create!(name: "Worker", adapter: "remote_transcoder")
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :processing,
          started_at: 5.hours.ago,
        )

      described_class.new.execute(video_asset_id: asset.id, attempt: 1)

      expect(asset.reload.state).to eq("failed")
      expect(asset.error_code).to eq("processing_timeout")
    end
  end

  describe Jobs::MigrateVideoProvider do
    it "reassigns assets to target provider and enqueues reprocessing + delayed old cleanup" do
      p1 = VideoProvider.create!(name: "Old", adapter: "remote_transcoder")
      p2 = VideoProvider.create!(name: "New", adapter: "mux")
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: p1,
          state: :ready,
          storage_prefix: "uploads/default/videos/aa/aaa111",
          manifest_path: "master.m3u8",
        )

      Jobs::ProcessVideoAsset.jobs.clear
      Jobs::DeleteVideoAssetStorage.jobs.clear

      described_class.new.execute(source_provider_id: p1.id, target_provider_id: p2.id)

      expect(asset.reload.video_provider_id).to eq(p2.id)
      expect(asset.state).to eq("queued")
      expect(Jobs::ProcessVideoAsset.jobs.size).to eq(1)
      expect(Jobs::DeleteVideoAssetStorage.jobs.size).to eq(1)
    end
  end
end
