# frozen_string_literal: true

RSpec.describe VideoAsset do
  fab!(:user)
  let!(:provider) do
    VideoProvider.create!(
      name: "Remote Worker",
      adapter: "remote_transcoder",
      is_default: true,
      config: {
        "worker_url" => "https://transcoder.example.com",
      },
    )
  end

  before do
    extensions = SiteSetting.authorized_extensions.split("|")
    SiteSetting.authorized_extensions = (extensions | %w[mp4 mov jpg]).join("|")
  end

  describe "Upload lifecycle integration" do
    it "automatically creates a queued VideoAsset and enqueues ProcessVideoAsset when video_platform_enabled" do
      SiteSetting.video_platform_enabled = true
      Jobs::ProcessVideoAsset.jobs.clear

      upload = Fabricate(:video_upload, user: user)

      expect(upload.video_asset).to be_present
      expect(upload.video_asset.state).to eq("queued")
      expect(upload.video_asset.video_provider).to eq(provider)
      expect(Jobs::ProcessVideoAsset.jobs.size).to eq(1)
    end

    it "enqueues DeleteVideoAssetStorage when Upload is destroyed" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :ready,
          storage_prefix: "uploads/default/videos/ab/abc123",
          manifest_path: "master.m3u8",
        )
      Jobs::DeleteVideoAssetStorage.jobs.clear

      upload.destroy

      expect(VideoAsset.exists?(asset.id)).to eq(false)
      expect(Jobs::DeleteVideoAssetStorage.jobs.size).to eq(1)
      expect(Jobs::DeleteVideoAssetStorage.jobs.last["args"].first["storage_prefix"]).to eq(
        "uploads/default/videos/ab/abc123",
      )
    end

    it "removes the video's poster when the upload is destroyed" do
      upload = Fabricate(:video_upload, user:, skip_video_conversion: true)
      poster = Fabricate(:image_upload, user:)
      asset =
        VideoAsset.create!(
          upload:,
          video_provider: provider,
          poster_upload: poster,
          state: :ready,
          storage_prefix: "uploads/default/videos/ab/abc123",
        )
      asset.link_poster_to_references!
      Jobs.run_immediately!

      upload.destroy

      expect(Upload.exists?(poster.id)).to eq(false)
    end
  end

  describe "#public_manifest_url" do
    let(:asset) do
      Fabricate(
        :video_asset,
        video_provider: provider,
        state: :ready,
        storage_prefix: "videos/ab/abc123",
        manifest_path: "hls/master.m3u8",
      )
    end

    before { setup_s3 }

    it "is where the store keeps the manifest" do
      expect(asset.public_manifest_url).to eq(
        "#{Discourse.store.absolute_base_url}/videos/ab/abc123/hls/master.m3u8",
      )
    end

    it "is under the folder of the bucket that the site was given" do
      SiteSetting.s3_upload_bucket = "s3-upload-bucket/site1"

      expect(asset.public_manifest_url).to eq(
        "#{Discourse.store.absolute_base_url}/site1/videos/ab/abc123/hls/master.m3u8",
      )
    end

    it "is on the CDN in front of that folder" do
      SiteSetting.s3_upload_bucket = "s3-upload-bucket/site1"
      SiteSetting.s3_cdn_url = "https://cdn.example.com"

      expect(asset.public_manifest_url).to eq(
        "https://cdn.example.com/videos/ab/abc123/hls/master.m3u8",
      )
    end
  end

  describe "MessageBus security scoping" do
    it "publishes publicly for public videos with playback URLs when ready" do
      public_upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      public_asset =
        VideoAsset.create!(
          upload: public_upload,
          video_provider: provider,
          state: :ready,
          progress_percent: 100,
          storage_prefix: "uploads/default/videos/ab/abc123",
          manifest_path: "master.m3u8",
        )

      messages =
        MessageBus.track_publish(public_asset.message_bus_channel) do
          public_asset.publish_status_update!
        end
      expect(messages.size).to eq(1)
      expect(messages.first.user_ids).to be_nil
      expect(messages.first.group_ids).to be_nil
      expect(messages.first.data[:manifest_url]).to include(
        "/uploads/default/videos/ab/abc123/master.m3u8",
      )
      expect(messages.first.data).not_to have_key(:secure)
    end

    it "scopes to trust_level_0 when login_required is enabled" do
      SiteSetting.login_required = true
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :processing,
          progress_percent: 45,
        )

      messages =
        MessageBus.track_publish(asset.message_bus_channel) { asset.publish_status_update! }
      expect(messages.size).to eq(1)
      expect(messages.first.group_ids).to contain_exactly(Group::AUTO_GROUPS[:trust_level_0])
    end

    it "scopes to staff for whispers and deleted posts" do
      whisper_post = Fabricate(:whisper, user: user)
      whisper_upload =
        Fabricate(
          :video_upload,
          user: user,
          skip_video_conversion: true,
          access_control_post_id: whisper_post.id,
        )
      whisper_asset =
        VideoAsset.create!(
          upload: whisper_upload,
          video_provider: provider,
          state: :processing,
          progress_percent: 50,
        )

      messages =
        MessageBus.track_publish(whisper_asset.message_bus_channel) do
          whisper_asset.publish_status_update!
        end
      expect(messages.size).to eq(1)
      expect(messages.first.group_ids).to contain_exactly(Group::AUTO_GROUPS[:staff])

      deleted_post = Fabricate(:post, user: user)
      deleted_post.trash!
      deleted_upload =
        Fabricate(
          :video_upload,
          user: user,
          skip_video_conversion: true,
          access_control_post_id: deleted_post.id,
        )
      deleted_asset =
        VideoAsset.create!(
          upload: deleted_upload,
          video_provider: provider,
          state: :processing,
          progress_percent: 50,
        )

      deleted_messages =
        MessageBus.track_publish(deleted_asset.message_bus_channel) do
          deleted_asset.publish_status_update!
        end
      expect(deleted_messages.size).to eq(1)
      expect(deleted_messages.first.group_ids).to contain_exactly(Group::AUTO_GROUPS[:staff])
    end
  end

  describe "credit allocation & usage metering" do
    it "records encode usage and enforces monthly credit quota" do
      allocation =
        VideoCreditAllocation.create!(
          video_provider: provider,
          monthly_encoded_minutes: 1,
          soft_limit_percentage: 50,
          last_reset_at: Time.zone.now,
        )

      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :ready,
          duration_ms: 45_000,
          total_output_bytes: 5_000_000,
        )

      expect(provider.within_credit_quota?).to eq(true)
      asset.record_encode_usage!

      expect(allocation.reload.monthly_used_seconds).to eq(45)
      expect(allocation.soft_limit_reached?).to eq(true)
      expect(provider.within_credit_quota?).to eq(true)

      allocation.record_usage!(20)
      expect(provider.within_credit_quota?).to eq(false)
    end

    it "computes remaining_seconds and usage_percentage without writing to DB on month rollover" do
      allocation =
        VideoCreditAllocation.create!(
          video_provider: provider,
          monthly_encoded_minutes: 10,
          monthly_used_seconds: 120,
          last_reset_at: 2.months.ago,
        )

      expect(allocation.effective_used_seconds).to eq(0)
      expect(allocation.remaining_seconds).to eq(600)
      expect(allocation.usage_percentage).to eq(0.0)
      expect(allocation.reload.monthly_used_seconds).to eq(120)
    end
  end

  describe "Upload#local?" do
    it "returns false when url is blank" do
      expect(Upload.new(url: "").local?).to eq(false)
      expect(Upload.new(url: "/uploads/default/original/1X/abc.mp4").local?).to eq(true)
    end
  end

  describe "#claim_completion!" do
    it "is given to the first to ask for it only" do
      SiteSetting.authorized_extensions = "mp4"
      asset = Fabricate(:video_asset)
      loaded_before = VideoAsset.find(asset.id)

      expect(asset.claim_completion!).to eq(true)
      expect(loaded_before.claim_completion!).to eq(false)
      expect(asset).to have_attributes(completed_at: be_present, changed?: false)
    end
  end

  describe "#link_poster_to_references!" do
    it "adds the poster UploadReference to referencing posts without removing existing post uploads" do
      post = Fabricate(:post, user: user)
      video_upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      other_image = Fabricate(:image_upload, user: user)
      poster_upload = Fabricate(:image_upload, user: user)

      UploadReference.ensure_exist!(upload_ids: [video_upload.id, other_image.id], target: post)
      asset =
        VideoAsset.create!(
          upload: video_upload,
          video_provider: provider,
          poster_upload: poster_upload,
          state: :ready,
        )

      asset.link_poster_to_references!

      post_upload_ids = UploadReference.where(target: post).pluck(:upload_id)
      expect(post_upload_ids).to contain_exactly(video_upload.id, other_image.id, poster_upload.id)
      expect(post.topic.reload.image_upload_id).to eq(poster_upload.id)
    end
  end

  describe "a video whose files the web server sends" do
    let(:asset) do
      VideoAsset.create!(
        upload: Fabricate(:video_upload, user: user, skip_video_conversion: true),
        video_provider: provider,
        state: :ready,
        storage_prefix: "uploads/default/videos/aa/aaa111",
        manifest_path: "master.m3u8",
        fallback_mp4_path: "fallback.mp4",
      )
    end

    def serialized_for(guardian)
      VideoAssetSerializer.new(asset, scope: guardian, root: false).as_json
    end

    it "gives everyone the addresses of its files" do
      expect(serialized_for(Guardian.new)).to include(:manifest_url, :fallback_mp4_url)

      messages =
        MessageBus.track_publish(asset.message_bus_channel) { asset.publish_status_update! }
      expect(messages.first.group_ids).to be_nil
    end

    it "keeps the addresses from visitors of a site that does not let them download files" do
      SiteSetting.prevent_anons_from_downloading_files = true

      expect(serialized_for(Guardian.new)).not_to include(:manifest_url, :fallback_mp4_url)
      expect(serialized_for(user.guardian)).to include(:manifest_url, :fallback_mp4_url)

      messages =
        MessageBus.track_publish(asset.message_bus_channel) { asset.publish_status_update! }
      expect(messages.first.group_ids).to contain_exactly(Group::AUTO_GROUPS[:trust_level_0])
    end

    it "keeps provider-managed addresses from visitors when anonymous downloads are prevented" do
      SiteSetting.prevent_anons_from_downloading_files = true
      mux_provider = VideoProvider.create!(name: "Mux", adapter: "mux")
      mux_asset =
        VideoAsset.create!(
          upload: Fabricate(:video_upload, user: user, skip_video_conversion: true),
          video_provider: mux_provider,
          state: :ready,
          external_asset_id: "mux_1",
          external_playback_id: "pb_1",
        )

      expect(
        VideoAssetSerializer.new(mux_asset, scope: Guardian.new, root: false).as_json,
      ).not_to include(:manifest_url, :storyboard_url)
      expect(
        VideoAssetSerializer.new(mux_asset, scope: user.guardian, root: false).as_json,
      ).to include(:manifest_url)
    end
  end

  describe "#original_playable?" do
    fab!(:upload) { Fabricate(:upload, extension: "mp4") }
    let(:asset) { VideoAsset.create!(upload: upload, video_provider: provider, state: :ready) }

    it "is true while the uploaded file is stored here" do
      expect(asset.original_playable?).to eq(true)
    end

    it "is false once the original was pruned" do
      asset.update!(source_pruned_at: Time.zone.now)

      expect(asset.original_playable?).to eq(false)
    end

    it "is false for a video its provider ingested directly" do
      upload.update_columns(url: "")

      expect(asset.original_playable?).to eq(false)
    end
  end
end
