# frozen_string_literal: true

RSpec.describe VideoPlatform do
  fab!(:user)

  before do
    extensions = SiteSetting.authorized_extensions.split("|")
    SiteSetting.authorized_extensions = (extensions | %w[mp4 mov]).join("|")
    SiteSetting.video_platform_enabled = true
  end

  describe Jobs::SyncVideoAssetSecurity do
    subject(:execute) { described_class.new.execute(video_asset_id: asset.id) }

    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      provider =
        Fabricate(
          :video_provider,
          adapter: "cloudflare_stream",
          config: {
            "account_id" => "acct_123",
          },
          credentials: {
            api_token: "cf_tok_123",
          },
        )
      Fabricate(
        :direct_video_asset,
        video_provider: provider,
        state: :ready,
        external_asset_id: "cf_uid_1",
      )
    end

    let(:provider_status) { 200 }
    let!(:update_video) do
      stub_request(
        :post,
        "https://api.cloudflare.com/client/v4/accounts/acct_123/stream/cf_uid_1",
      ).with(body: { requireSignedURLs: true }.to_json).to_return(
        status: provider_status,
        body: { success: true }.to_json,
      )
    end

    before do
      enable_secure_uploads
      asset.upload.update!(secure: true)
    end

    it "has the provider restrict playback of a secure video" do
      execute

      expect(update_video).to have_been_requested
    end

    context "when the provider does not take the change" do
      let(:provider_status) { 500 }

      it "fails, so that it is tried again" do
        expect { execute }.to raise_error(described_class::SyncFailed)
      end
    end
  end

  describe Jobs::SyncAccessControlForUploads do
    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:direct_video_asset)
    end

    it "has the provider of a video among the uploads follow the change" do
      described_class.new.execute(upload_ids: [asset.upload_id])

      expect_job_enqueued(job: :sync_video_asset_security, args: { video_asset_id: asset.id })
    end
  end

  describe Jobs::DeleteVideoAssetStorage do
    subject(:execute) do
      described_class.new.execute(video_provider_id: provider.id, external_asset_id: "mux_asset_1")
    end

    fab!(:provider, :direct_video_provider)

    let(:provider_status) { 204 }
    let!(:delete_video) do
      stub_request(:delete, "https://api.mux.com/video/v1/assets/mux_asset_1").to_return(
        status: provider_status,
      )
    end

    it "removes the video its provider keeps" do
      execute

      expect(delete_video).to have_been_requested
    end

    context "when the provider does not remove it" do
      let(:provider_status) { 503 }

      it "fails, so that it is tried again" do
        expect { execute }.to raise_error(described_class::DeleteFailed)
      end
    end

    context "when the video was moved to another provider" do
      subject(:execute) do
        described_class.new.execute(
          video_provider_id: provider.id,
          external_asset_id: "mux_asset_1",
          migrated_video_asset_id: asset.id,
          migrated_to_provider_id: target.id,
          previous: {
            "state" => "ready",
            "external_asset_id" => "mux_asset_1",
            "external_playback_id" => "mux_playback_1",
          },
        )
      end

      fab!(:target) { VideoProvider.create!(name: "New", adapter: "remote_transcoder") }
      fab!(:asset) do
        SiteSetting.authorized_extensions = "mp4"
        Fabricate(
          :direct_video_asset,
          video_provider: target,
          state: :processing,
          external_asset_id: nil,
          storage_prefix: "uploads/default/videos/aa/new111",
        )
      end

      it "keeps what the old provider has while the new one is still encoding" do
        expect { execute }.to change { Jobs::DeleteVideoAssetStorage.jobs.size }.by(1)

        expect(delete_video).not_to have_been_requested
        expect(Jobs::DeleteVideoAssetStorage.jobs.last["args"].first).to include(
          "migrated_video_asset_id" => asset.id,
          "rechecks" => 1,
        )
      end

      it "removes it once the new provider has the video ready" do
        asset.update!(state: :ready)

        execute

        expect(delete_video).to have_been_requested
      end

      it "gives the video back to the old provider when the new one fails it" do
        asset.update!(state: :failed, error_code: "quota_exceeded")

        execute

        expect(delete_video).not_to have_been_requested
        expect(asset.reload).to have_attributes(
          video_provider_id: provider.id,
          state: "ready",
          external_asset_id: "mux_asset_1",
          external_playback_id: "mux_playback_1",
          error_code: nil,
        )
        expect(Jobs::DeleteVideoAssetStorage.jobs.last["args"].first).to include(
          "video_provider_id" => target.id,
          "storage_prefix" => "uploads/default/videos/aa/new111",
        )
        expect(Jobs::SyncVideoAssetSecurity.jobs.last["args"].first).to include(
          "video_asset_id" => asset.id,
        )
      end
    end
  end

  describe Jobs::BackupVideoSource do
    subject(:execute) { described_class.new.execute(video_asset_id: asset.id, attempt:) }

    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      provider = Fabricate(:direct_video_provider, backup_to_store: true)
      Fabricate(
        :direct_video_asset,
        video_provider: provider,
        state: :ready,
        external_asset_id: "mux_asset_1",
      )
    end

    let(:attempt) { nil }
    let(:master) { { status: "preparing" } }

    before do
      stub_request(:put, "https://api.mux.com/video/v1/assets/mux_asset_1/master-access").to_return(
        status: 200,
        body: { data: { id: "mux_asset_1" } }.to_json,
      )
      stub_request(:get, "https://api.mux.com/video/v1/assets/mux_asset_1").to_return(
        status: 200,
        body: { data: { id: "mux_asset_1", master: } }.to_json,
      )
    end

    it "comes back later while the provider is still preparing the original" do
      freeze_time

      execute

      expect_job_enqueued(
        job: :backup_video_source,
        args: {
          video_asset_id: asset.id,
          attempt: 1,
        },
        at: 1.minute.from_now,
      )
      expect(asset.reload.source_backed_up_at).to be_nil
    end

    context "when the original is ready" do
      let(:master) { { status: "ready", url: "https://master.mux.com/mux_asset_1/master.mp4" } }

      it "stores it as the upload's file" do
        stub_request(:get, "https://master.mux.com/mux_asset_1/master.mp4").to_return(
          status: 200,
          body: "original video bytes",
        )

        execute

        expect(asset.reload.source_backed_up_at).to be_present
        expect(asset.upload.reload).to have_attributes(filesize: 20, url: be_present)
      end

      it "stores it as a secure file when the upload became secure while it was fetched" do
        setup_s3
        stub_s3_store
        stub_request(:get, "https://master.mux.com/mux_asset_1/master.mp4").to_return do
          asset.upload.update_columns(secure: true)
          { status: 200, body: "original video bytes" }
        end

        execute

        access_given =
          Discourse
            .store
            .s3_helper
            .s3_client
            .api_requests
            .select { |request| %i[put_object put_object_acl].include?(request[:operation_name]) }
            .map { |request| request[:params][:acl] }
        expect(access_given).to be_present.and all(eq("private"))
      end
    end

    context "when the original is larger than a video may be on the site" do
      let(:master) { { status: "ready", url: "https://master.mux.com/mux_asset_1/master.mp4" } }

      before { SiteSetting.max_attachment_size_kb = 1 }

      it "leaves it at the provider" do
        stub_request(:get, "https://master.mux.com/mux_asset_1/master.mp4").to_return(
          status: 200,
          body: "a" * 2048,
        )

        expect { execute }.not_to raise_error

        expect(asset.reload.source_backed_up_at).to be_nil
        expect(asset.upload.reload.url).to be_blank
      end

      it "takes one as large as a video of its own limit may be" do
        SiteSetting.video_platform_enabled = true
        SiteSetting.video_max_size_kb = 4
        stub_request(:get, "https://master.mux.com/mux_asset_1/master.mp4").to_return(
          status: 200,
          body: "a" * 2048,
        )

        execute

        expect(asset.reload.source_backed_up_at).to be_present
      end
    end

    context "when the download fails" do
      let(:master) { { status: "ready", url: "https://master.mux.com/mux_asset_1/master.mp4" } }

      it "fails, so that it is tried again" do
        stub_request(:get, "https://master.mux.com/mux_asset_1/master.mp4").to_return(status: 503)

        expect { execute }.to raise_error(StandardError, /HTTP 503/)

        expect(asset.reload.source_backed_up_at).to be_nil
      end
    end

    context "when the provider sends the download on to another address" do
      let(:master) { { status: "ready", url: "https://master.mux.com/mux_asset_1/master.mp4" } }

      it "follows it to the file" do
        stub_request(:get, "https://master.mux.com/mux_asset_1/master.mp4").to_return(
          status: 302,
          headers: {
            "Location" => "/mux_asset_1/dl/master.mp4?s=signature",
          },
        )
        stub_request(
          :get,
          "https://master.mux.com/mux_asset_1/dl/master.mp4?s=signature",
        ).to_return(status: 200, body: "original video bytes")

        execute

        expect(asset.reload.source_backed_up_at).to be_present
        expect(asset.upload.reload).to have_attributes(filesize: 20, url: be_present)
      end

      it "stores nothing when it is only ever sent on" do
        stub_request(:get, "https://master.mux.com/mux_asset_1/master.mp4").to_return(
          status: 302,
          headers: {
            "Location" => "https://master.mux.com/mux_asset_1/master.mp4",
          },
        )

        expect { execute }.to raise_error(StandardError, /redirected too many times/)

        expect(asset.reload.source_backed_up_at).to be_nil
        expect(asset.upload.reload.url).to be_blank
      end
    end

    context "when the original never became ready" do
      let(:attempt) { described_class::MAX_WAITS_FOR_SOURCE }

      it "gives up" do
        execute

        expect_not_enqueued_with(job: :backup_video_source)
      end
    end

    context "when the provider only serves files to requests that name the site" do
      fab!(:asset) do
        SiteSetting.authorized_extensions = "mp4"
        provider =
          Fabricate(
            :video_provider,
            adapter: "bunny_stream",
            backup_to_store: true,
            config: {
              "library_id" => "42",
              "cdn_hostname" => "vz-abc.b-cdn.net",
            },
            credentials: {
              api_key: "bunny_api",
              token_auth_key: "bunny_tok",
            },
          )
        Fabricate(
          :direct_video_asset,
          video_provider: provider,
          state: :ready,
          external_asset_id: "bunny-guid-1",
        )
      end

      it "names the site when it downloads the original" do
        stub_request(:get, %r{\Ahttps://vz-abc\.b-cdn\.net/.+/bunny-guid-1/original\z}).with(
          headers: {
            "Referer" => "#{Discourse.base_url}/",
          },
        ).to_return(status: 200, body: "original video bytes")

        execute

        expect(asset.reload.source_backed_up_at).to be_present
        expect(asset.upload.reload).to have_attributes(filesize: 20, url: be_present)
      end
    end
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

  describe Jobs::ProcessVideoAsset do
    it "sends nothing of a secure video to a provider that cannot restrict its playback" do
      enable_secure_uploads
      upload = Fabricate(:video_upload, user:, secure: true, skip_video_conversion: true)
      asset = Fabricate(:video_asset, upload:, video_provider: Fabricate(:direct_video_provider))

      described_class.new.execute(video_asset_id: asset.id)

      expect(asset.reload).to have_attributes(
        state: "failed",
        error_code: "secure_playback_not_configured",
        external_asset_id: nil,
      )
    end

    context "when the video's file is not in the store yet" do
      subject(:execute) { described_class.new.execute(video_asset_id: asset.id, retry_count:) }

      fab!(:asset) do
        SiteSetting.authorized_extensions = "mp4"
        Fabricate(
          :video_asset,
          upload: Fabricate(:video_upload, url: "", skip_video_conversion: true),
        )
      end

      let(:retry_count) { 3 }

      before { freeze_time }

      it "looks again later, after longer each time" do
        execute

        expect(asset.reload).to be_state_queued
        expect_job_enqueued(
          job: :process_video_asset,
          args: {
            video_asset_id: asset.id,
            retry_count: 4,
          },
          at: 2.minutes.from_now,
        )
      end

      context "when it was looked for as often as it may be" do
        let(:retry_count) { described_class::MAX_URL_WAIT_RETRIES }

        it "fails the video" do
          execute

          expect(asset.reload).to have_attributes(state: "failed", error_code: "missing_source_url")
        end
      end
    end

    it "sends a video its provider is already encoding no second time" do
      SiteSetting.authorized_extensions = "mp4"
      asset =
        Fabricate(
          :video_asset,
          video_provider: Fabricate(:direct_video_provider),
          state: :processing,
          external_asset_id: "mux_asset_1",
        )
      create_video = stub_request(:post, "https://api.mux.com/video/v1/assets")

      described_class.new.execute(video_asset_id: asset.id)

      expect(create_video).not_to have_been_requested
      expect(asset.reload).to be_state_processing
    end

    context "when the provider cannot take the video for now" do
      subject(:execute) { described_class.new.execute(video_asset_id: asset.id, submit_retries:) }

      fab!(:asset) do
        SiteSetting.authorized_extensions = "mp4"
        Fabricate(:video_asset, video_provider: Fabricate(:direct_video_provider))
      end

      let(:submit_retries) { nil }

      before { freeze_time }

      it "tries again later when the provider says it is busy" do
        stub_request(:post, "https://api.mux.com/video/v1/assets").to_return(
          status: 503,
          body: "<html>Service unavailable</html>",
        )

        execute

        expect(asset.reload).to be_state_queued
        expect_job_enqueued(
          job: :process_video_asset,
          args: {
            video_asset_id: asset.id,
            submit_retries: 1,
          },
          at: 1.minute.from_now,
        )
      end

      it "tries again later when the provider is not reached" do
        stub_request(:post, "https://api.mux.com/video/v1/assets").to_raise(Errno::ECONNREFUSED)

        execute

        expect(asset.reload).to be_state_queued
        expect_job_enqueued(
          job: :process_video_asset,
          args: {
            video_asset_id: asset.id,
            submit_retries: 1,
          },
          at: 1.minute.from_now,
        )
      end

      it "fails the video when the provider refuses it" do
        stub_request(:post, "https://api.mux.com/video/v1/assets").to_return(
          status: 400,
          body: { error: { messages: ["Invalid input"] } }.to_json,
        )

        execute

        expect(asset.reload).to have_attributes(state: "failed", error_code: "mux_error")
        expect_not_enqueued_with(job: :process_video_asset)
      end

      context "when it was tried as often as it may be" do
        let(:submit_retries) { described_class::MAX_SUBMIT_RETRIES }

        it "fails the video" do
          stub_request(:post, "https://api.mux.com/video/v1/assets").to_return(status: 503)

          execute

          expect(asset.reload).to have_attributes(
            state: "failed",
            error_code: "provider_unavailable",
          )
          expect_not_enqueued_with(job: :process_video_asset)
        end
      end
    end
  end

  describe Jobs::MigrateVideoProvider do
    it "leaves a secure video with its provider when the target cannot restrict its playback" do
      enable_secure_uploads
      source = VideoProvider.create!(name: "Old", adapter: "remote_transcoder")
      upload = Fabricate(:video_upload, user:, secure: true, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload:,
          video_provider: source,
          state: :ready,
          storage_prefix: "videos/aa/aaa111",
          manifest_path: "master.m3u8",
        )

      described_class.new.execute(
        source_provider_id: source.id,
        target_provider_id: Fabricate(:direct_video_provider).id,
      )

      expect(asset.reload).to have_attributes(
        video_provider_id: source.id,
        state: "ready",
        manifest_path: "master.m3u8",
      )
    end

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
      expect(Jobs::DeleteVideoAssetStorage.jobs.last["args"].first).to include(
        "video_provider_id" => p1.id,
        "migrated_video_asset_id" => asset.id,
        "migrated_to_provider_id" => p2.id,
        "previous" => a_hash_including("state" => "ready", "manifest_path" => "master.m3u8"),
      )
    end

    it "has the new encode write away from the files that are removed later" do
      worker = {
        config: {
          "worker_url" => "https://transcoder.example.com",
        },
        credentials: {
          shared_secret: "fleet_secret",
        },
      }
      source = VideoProvider.create!(name: "Old", adapter: "remote_transcoder", **worker)
      target = VideoProvider.create!(name: "New", adapter: "remote_transcoder", **worker)
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: source,
          state: :ready,
          manifest_path: "master.m3u8",
        )
      asset.update!(storage_prefix: source.adapter_instance.storage_prefix_for(asset))
      replaced_prefix = asset.storage_prefix
      stub_request(:post, "https://transcoder.example.com/v1/jobs").to_return(
        status: 202,
        body: { job_id: "job_1" }.to_json,
      )

      expect_enqueued_with(
        job: :delete_video_asset_storage,
        args: {
          storage_prefix: replaced_prefix,
        },
      ) do
        described_class.new.execute(source_provider_id: source.id, target_provider_id: target.id)
      end
      Jobs::ProcessVideoAsset.new.execute(video_asset_id: asset.id)

      expect(asset.reload.storage_prefix).to be_present
      expect(asset.storage_prefix).not_to eq(replaced_prefix)
    end
  end
end
