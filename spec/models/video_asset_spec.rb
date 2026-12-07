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
    it "publishes publicly for public videos and scopes to allowed users for private PM videos" do
      public_upload =
        Fabricate(:video_upload, user: user, skip_video_conversion: true, secure: false)
      public_asset =
        VideoAsset.create!(
          upload: public_upload,
          video_provider: provider,
          state: :processing,
          progress_percent: 45,
        )

      messages =
        MessageBus.track_publish(public_asset.message_bus_channel) do
          public_asset.publish_status_update!
        end
      expect(messages.size).to eq(1)
      expect(messages.first.user_ids).to be_nil
      expect(messages.first.data[:progress_percent]).to eq(45)

      enable_secure_uploads
      other_user = Fabricate(:user)
      pm_topic = Fabricate(:private_message_topic, user: user, recipient: other_user)
      pm_post = Fabricate(:post, topic: pm_topic, user: user)
      secure_upload =
        Fabricate(
          :video_upload,
          user: user,
          skip_video_conversion: true,
          secure: true,
          access_control_post_id: pm_post.id,
        )
      secure_asset =
        VideoAsset.create!(
          upload: secure_upload,
          video_provider: provider,
          state: :ready,
          progress_percent: 100,
          storage_prefix: "uploads/default/videos/cd/cde456",
          manifest_path: "master.m3u8",
        )

      sec_messages =
        MessageBus.track_publish(secure_asset.message_bus_channel) do
          secure_asset.publish_status_update!
        end
      expect(sec_messages.size).to eq(1)
      expect(sec_messages.first.user_ids).to include(user.id, other_user.id)
      expect(sec_messages.first.data[:manifest_url]).to be_nil
    end
  end

  describe "#sync_security!" do
    it "has the provider follow a change of who may see the upload" do
      asset = Fabricate(:direct_video_asset)

      asset.upload.update_secure_status(override: true)

      expect_job_enqueued(job: :sync_video_asset_security, args: { video_asset_id: asset.id })
    end

    it "makes the tracks uploaded for the video as private as the video" do
      asset = Fabricate(:direct_video_asset)
      captions = Fabricate(:upload)
      asset.video_tracks.create!(language: "en", label: "English", upload: captions)

      asset.upload.update_secure_status(override: true)

      expect(captions.reload.secure).to eq(true)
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

    it "has the poster's readers checked against the post the video is kept for" do
      post = Fabricate(:private_message_post, user: user)
      video_upload =
        Fabricate(
          :video_upload,
          user: user,
          skip_video_conversion: true,
          access_control_post_id: post.id,
        )
      poster_upload = Fabricate(:image_upload, user: user)
      UploadReference.ensure_exist!(upload_ids: [video_upload.id], target: post)
      asset =
        VideoAsset.create!(
          upload: video_upload,
          video_provider: provider,
          poster_upload: poster_upload,
          state: :ready,
        )

      asset.link_poster_to_references!

      expect(poster_upload.reload.access_control_post_id).to eq(post.id)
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
