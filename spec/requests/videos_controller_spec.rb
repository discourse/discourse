# frozen_string_literal: true

RSpec.describe VideosController do
  fab!(:user)
  fab!(:other_user, :user)

  before do
    extensions = SiteSetting.authorized_extensions.split("|")
    SiteSetting.authorized_extensions = (extensions | %w[mp4 mov jpg vtt]).join("|")
    SiteSetting.video_platform_enabled = true
  end

  describe "remote transcoder callback flow" do
    let!(:provider) do
      VideoProvider.create!(
        name: "Local Remote Worker",
        adapter: "remote_transcoder",
        is_default: true,
        config: {
          "worker_url" => "https://worker.example.com",
        },
        credentials: {
          shared_secret: "secret_abc",
        },
      )
    end

    it "completes presign -> local upload -> progress -> complete -> zero-rebake post serialization" do
      topic = Fabricate(:topic, user: user)
      post_record = Fabricate(:post, topic: topic, user: user)

      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      UploadReference.ensure_exist!(upload_ids: [upload.id], target: post_record)
      post_record.update_columns(cooked: "<div class=\"video-placeholder-container\"></div>")

      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :queued,
          storage_prefix:
            provider.adapter_instance.storage_prefix_for(VideoAsset.new(token: "toktest123456")),
        )
      asset.update!(storage_prefix: provider.adapter_instance.storage_prefix_for(asset))
      cb_token = provider.adapter_instance.issue_callback_token(asset)
      auth = { "Authorization" => "Bearer #{cb_token}" }

      # 1. Unauthorized callback rejected
      post "/videos/transcoder/jobs/#{asset.token}/progress.json", params: { state: "probing" }
      expect(response.status).to eq(401)

      # 2. Progress with probe metadata accepted
      post "/videos/transcoder/jobs/#{asset.token}/progress.json",
           params: {
             state: "processing",
             progress_percent: 40,
             probe: {
               duration_ms: 12_000,
               width: 1920,
               height: 1080,
               frame_rate: 30.0,
               has_audio: true,
               source_codec: "hevc",
               hdr_format: "hlg",
             },
           },
           headers: auth
      expect(response.status).to eq(200)
      expect(asset.reload.progress_percent).to eq(40)
      expect(asset.hdr_format).to eq("hlg")

      # 3. Presign outputs on LocalStore returns authenticated local PUT URLs
      post "/videos/transcoder/jobs/#{asset.token}/presign-outputs.json",
           params: {
             files: [
               { path: "master.m3u8", content_type: "application/vnd.apple.mpegurl" },
               { path: "720p/index.m3u8", content_type: "application/vnd.apple.mpegurl" },
               { path: "720p/seg_0001.m4s", content_type: "video/iso.segment" },
             ],
           },
           headers: auth
      expect(response.status).to eq(200)
      expect(response.parsed_body["uploads"].size).to eq(3)

      # 4. Upload HLS master, variant playlist, and segment
      master_m3u8 =
        "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720\n720p/index.m3u8\n"
      variant_m3u8 = "#EXTM3U\n#EXTINF:4.0,\nseg_0001.m4s\n#EXT-X-ENDLIST\n"

      put "/videos/transcoder/jobs/#{asset.token}/upload/master.m3u8",
          params: master_m3u8,
          headers: auth
      expect(response.status).to eq(200)
      put "/videos/transcoder/jobs/#{asset.token}/upload/720p/index.m3u8",
          params: variant_m3u8,
          headers: auth
      expect(response.status).to eq(200)
      put "/videos/transcoder/jobs/#{asset.token}/upload/720p/seg_0001.m4s",
          params: "FAKE_M4S_BYTES",
          headers: auth.merge("CONTENT_TYPE" => "video/iso.segment")
      expect(response.status).to eq(200)
      put "/videos/transcoder/jobs/#{asset.token}/upload/storyboard.vtt",
          params: "WEBVTT\n\n00:00:00.000 --> 00:00:04.000\nsprite_0.jpg#xywh=0,0,160,90\n",
          headers: auth.merge("CONTENT_TYPE" => "text/vtt; charset=utf-8")
      expect(response.status).to eq(200)

      # 5. Complete callback
      post "/videos/transcoder/jobs/#{asset.token}/complete.json",
           params: {
             manifest_path: "master.m3u8",
             storyboard_vtt_path: "storyboard.vtt",
             renditions: [{ height: 720, width: 1280, bitrate: 2_000_000, codec: "h264" }],
             total_output_bytes: 1_234_567,
           },
           headers: auth
      expect(response.status).to eq(200)
      expect(asset.reload.state).to eq("ready")

      # 6. Zero-rebake TopicView preloading + PostSerializer includes public URLs
      topic_view = TopicView.new(topic.id, user)
      serialized_post =
        PostSerializer
          .new(post_record, scope: Guardian.new(user), root: false)
          .tap { |s| s.topic_view = topic_view }
          .as_json
      expect(serialized_post[:video_assets].size).to eq(1)
      expect(serialized_post[:video_assets].first[:token]).to eq(asset.token)
      expect(serialized_post[:video_assets].first).not_to have_key(:secure)
      expect(serialized_post[:video_assets].first[:manifest_url]).to include(
        "/#{asset.storage_prefix}/master.m3u8",
      )
      expect(serialized_post[:video_assets].first[:storyboard_url]).to include(
        "/#{asset.storage_prefix}/storyboard.vtt",
      )
    ensure
      if asset&.storage_prefix.present?
        provider.adapter_instance.delete_storage_prefix(asset.storage_prefix)
      end
    end

    it "instructs worker to abort early if probed duration exceeds video_max_duration_seconds" do
      SiteSetting.video_max_duration_seconds = 60
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :queued)
      cb_token = provider.adapter_instance.issue_callback_token(asset)

      post "/videos/transcoder/jobs/#{asset.token}/progress.json",
           params: {
             state: "probing",
             probe: {
               duration_ms: 120_000,
             },
           },
           headers: {
             "Authorization" => "Bearer #{cb_token}",
           }

      expect(response.status).to eq(422)
      expect(response.parsed_body["abort"]).to eq(true)
      expect(asset.reload.state).to eq("failed")
      expect(asset.error_code).to eq("duration_exceeded")
    end

    it "keeps a ready asset ready when a late failure is reported" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :ready,
          manifest_path: "hls/master.m3u8",
        )
      cb_token = provider.adapter_instance.issue_callback_token(asset)

      post "/videos/transcoder/jobs/#{asset.token}/complete.json",
           params: {
             state: "failed",
             error_code: "worker_crashed",
           },
           headers: {
             "Authorization" => "Bearer #{cb_token}",
           }

      expect(response.status).to eq(200)
      expect(asset.reload).to be_state_ready
      expect(asset.error_code).to be_nil
    end

    it "returns 413 when a worker output upload exceeds the size limit" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      SiteSetting.max_attachment_size_kb = 1
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :processing,
          storage_prefix: provider.adapter_instance.storage_prefix_for(VideoAsset.new(token: "t")),
        )
      cb_token = provider.adapter_instance.issue_callback_token(asset)

      put "/videos/transcoder/jobs/#{asset.token}/upload/720p/seg_0001.m4s",
          params: "a" * 2048,
          headers: {
            "Authorization" => "Bearer #{cb_token}",
            "CONTENT_TYPE" => "video/iso.segment",
          }

      expect(response.status).to eq(413)
    ensure
      if asset&.storage_prefix.present?
        provider.adapter_instance.delete_storage_prefix(asset.storage_prefix)
      end
    end

    it "rejects completion when reported duration exceeds video_max_duration_seconds" do
      SiteSetting.video_max_duration_seconds = 60
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :processing,
          storage_prefix: "uploads/default/videos/aa/aaa111",
        )
      cb_token = provider.adapter_instance.issue_callback_token(asset)

      post "/videos/transcoder/jobs/#{asset.token}/complete.json",
           params: {
             manifest_path: "master.m3u8",
             duration_ms: 120_000,
           },
           headers: {
             "Authorization" => "Bearer #{cb_token}",
           }

      expect(response.status).to eq(422)
      expect(asset.reload).to have_attributes(state: "failed", error_code: "duration_exceeded")
      expect_job_enqueued(
        job: :delete_video_asset_storage,
        args: {
          video_provider_id: provider.id,
          storage_prefix: "uploads/default/videos/aa/aaa111",
        },
      )
    end

    it "does not overwrite an already-ready asset on duplicate completion" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :ready,
          manifest_path: "original/master.m3u8",
        )
      cb_token = provider.adapter_instance.issue_callback_token(asset)

      post "/videos/transcoder/jobs/#{asset.token}/complete.json",
           params: {
             manifest_path: "other/master.m3u8",
           },
           headers: {
             "Authorization" => "Bearer #{cb_token}",
           }

      expect(response.status).to eq(200)
      expect(asset.reload.manifest_path).to eq("original/master.m3u8")
    end
  end

  describe "direct provider uploads" do
    let!(:mux_provider) do
      VideoProvider.create!(
        name: "Mux Default",
        adapter: "mux",
        is_default: true,
        credentials: {
          token_id: "id",
          token_secret: "sec",
        },
      )
    end

    it "creates a canonical Upload anchor + direct upload session and completes handshake" do
      sign_in(user)
      stub_request(:post, "https://api.mux.com/video/v1/uploads").to_return(
        status: 201,
        body: {
          data: {
            id: "mux_up_9",
            url: "https://storage.googleapis.com/mux-direct-9",
          },
        }.to_json,
      )

      post "/videos/direct-uploads.json",
           params: {
             filename: "demo.mov",
             filesize: 1024 * 1024,
             width: 1280,
             height: 720,
             duration_ms: 5000,
           }
      expect(response.status).to eq(200)
      data = response.parsed_body
      expect(data["short_url"]).to start_with("upload://")
      expect(data["upload_url"]).to eq("https://storage.googleapis.com/mux-direct-9")
      expect(UserUpload.exists?(user_id: user.id, upload_id: data["upload_id"])).to eq(true)

      post "/videos/direct-uploads/#{data["video_token"]}/complete.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("video_asset", "state")).to eq("queued")
    end

    it "lets only the user who sent a video say it was sent" do
      upload = Fabricate(:video_upload, user: user, url: "", skip_video_conversion: true)
      asset =
        VideoAsset.create!(upload: upload, video_provider: mux_provider, state: :pending_upload)
      sign_in(Fabricate(:moderator))

      post "/videos/direct-uploads/#{asset.token}/complete.json"

      expect(response.status).to eq(403)
      expect(asset.reload).to be_state_pending_upload
    end

    it "refuses an upload said to have no size" do
      sign_in(user)

      post "/videos/direct-uploads.json", params: { filename: "demo.mov", filesize: 0 }

      expect(response.status).to eq(400)
      expect(Upload.where(original_filename: "demo.mov")).to be_empty
    end

    it "holds a video to the size limit for videos, not the one for other files" do
      sign_in(user)
      SiteSetting.max_attachment_size_kb = 1024
      SiteSetting.video_max_size_kb = 10_240
      stub_request(:post, "https://api.mux.com/video/v1/uploads").to_return(
        status: 201,
        body: { data: { id: "mux_up_10", url: "https://storage.googleapis.com/mux-10" } }.to_json,
      )

      post "/videos/direct-uploads.json", params: { filename: "demo.mov", filesize: 5.megabytes }
      expect(response.status).to eq(200)

      post "/videos/direct-uploads.json", params: { filename: "long.mov", filesize: 11.megabytes }
      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include(
        I18n.t("upload.attachments.too_large_humanized", max_size: "10 MB"),
      )
    end

    it "keeps nothing of an upload the provider would not take" do
      sign_in(user)
      stub_request(:post, "https://api.mux.com/video/v1/uploads").to_return(
        status: 400,
        body: { error: { type: "invalid_parameters", messages: ["Plan limit reached"] } }.to_json,
      )

      expect {
        post "/videos/direct-uploads.json", params: { filename: "demo.mov", filesize: 1024 }
      }.not_to change { [Upload.count, VideoAsset.count] }

      expect(response.status).to eq(502)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("video_platform.errors.provider_unavailable"),
      )
    end

    context "when secure_uploads is enabled" do
      before do
        SiteSetting.stubs(:secure_uploads?).returns(true)
        sign_in(user)
      end

      it "refuses direct uploads" do
        expect {
          post "/videos/direct-uploads.json", params: { filename: "demo.mov", filesize: 1024 }
        }.not_to change { Upload.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("video_platform.errors.direct_upload_not_configured"),
        )
      end
    end

    it "rejects a video whose extension is not authorized" do
      SiteSetting.authorized_extensions = "jpg|png"
      sign_in(user)

      expect {
        post "/videos/direct-uploads.json", params: { filename: "demo.mov", filesize: 1024 }
      }.not_to change { Upload.count }

      expect(response.status).to eq(422)
    end

    it "rejects a video larger than the attachment size limit" do
      SiteSetting.max_attachment_size_kb = 1024
      sign_in(user)

      expect {
        post "/videos/direct-uploads.json", params: { filename: "demo.mov", filesize: 2.megabytes }
      }.not_to change { Upload.count }

      expect(response.status).to eq(422)
    end
  end

  describe "#cancel_direct_upload" do
    fab!(:upload) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:video_upload, user:, url: "", skip_video_conversion: true)
    end
    fab!(:asset) { Fabricate(:direct_video_asset, upload:) }

    it "discards the upload and has the provider drop it" do
      sign_in(user)

      expect { delete "/videos/direct-uploads/#{asset.token}.json" }.to change {
        Upload.where(id: upload.id).count
      }.from(1).to(0).and change { VideoAsset.where(id: asset.id).count }.from(1).to(0)

      expect(response.status).to eq(204)
      expect_job_enqueued(
        job: :delete_video_asset_storage,
        args: {
          video_provider_id: asset.video_provider_id,
          external_upload_id: asset.external_upload_id,
        },
      )
    end

    it "responds with 404 for another user's upload" do
      sign_in(other_user)

      expect { delete "/videos/direct-uploads/#{asset.token}.json" }.not_to change { Upload.count }

      expect(response.status).to eq(404)
    end

    it "responds with 409 once the video is used in a post" do
      sign_in(user)
      UploadReference.create!(upload:, target: Fabricate(:post, user:))

      expect { delete "/videos/direct-uploads/#{asset.token}.json" }.not_to change { Upload.count }

      expect(response.status).to eq(409)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("video_platform.errors.upload_in_use"),
      )
    end

    it "requires a logged in user" do
      expect { delete "/videos/direct-uploads/#{asset.token}.json" }.not_to change { Upload.count }

      expect(response.status).to eq(403)
    end
  end

  describe "#open_resumable_upload" do
    fab!(:provider) do
      Fabricate(
        :video_provider,
        adapter: "cloudflare_stream",
        config: {
          "account_id" => "acct_123",
          "customer_subdomain" => "customer-abc.cloudflarestream.com",
        },
        credentials: {
          api_token: "cf_tok_123",
        },
      )
    end
    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(
        :direct_video_asset,
        upload: Fabricate(:video_upload, user:, url: "", skip_video_conversion: true),
        video_provider: provider,
        external_upload_id: nil,
      )
    end

    let(:provider_response) do
      {
        status: 201,
        headers: {
          "Location" => "https://upload.cloudflarestream.com/tus/abc",
          "stream-media-id" => "cf_uid_1",
        },
      }
    end
    let!(:open_at_provider) do
      stub_request(
        :post,
        "https://api.cloudflare.com/client/v4/accounts/acct_123/stream?direct_user=true",
      ).to_return(provider_response)
    end

    it "answers the upload client with the address the provider wants the file sent to" do
      sign_in(user)

      post "/videos/direct-uploads/#{asset.token}/tus"

      expect(response.status).to eq(201)
      expect(response.headers["Location"]).to eq("https://upload.cloudflarestream.com/tus/abc")
      expect(response.headers["Tus-Resumable"]).to eq("1.0.0")
      expect(asset.reload.external_upload_id).to eq("cf_uid_1")
    end

    it "responds with 409 when the upload was already opened" do
      sign_in(user)
      asset.update!(external_upload_id: "cf_uid_0")

      post "/videos/direct-uploads/#{asset.token}/tus.json"

      expect(response.status).to eq(409)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("video_platform.errors.upload_already_started"),
      )
      expect(open_at_provider).not_to have_been_requested
    end

    it "responds with 404 for another user's upload" do
      sign_in(other_user)

      post "/videos/direct-uploads/#{asset.token}/tus.json"

      expect(response.status).to eq(404)
      expect(open_at_provider).not_to have_been_requested
    end

    it "requires a logged in user" do
      post "/videos/direct-uploads/#{asset.token}/tus.json"

      expect(response.status).to eq(403)
    end

    context "when the provider refuses the upload" do
      let(:provider_response) { { status: 500 } }

      it "responds with 502" do
        sign_in(user)

        post "/videos/direct-uploads/#{asset.token}/tus.json"

        expect(response.status).to eq(502)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("video_platform.errors.provider_unavailable"),
        )
      end
    end
  end

  describe "WebVTT caption tracks" do
    let!(:provider) do
      VideoProvider.create!(name: "Worker", adapter: "remote_transcoder", is_default: true)
    end

    it "uploads and serves valid WebVTT tracks and rejects invalid content" do
      sign_in(user)
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)

      post "/videos/#{asset.token}/tracks.json",
           params: {
             language: "en",
             label: "English",
             content: "not a vtt file",
           }
      expect(response.status).to eq(422)

      vtt = "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nHello Discourse!\n"
      post "/videos/#{asset.token}/tracks.json",
           params: {
             language: "en",
             label: "English",
             content: vtt,
           }
      expect(response.status).to eq(200)
      track_id = response.parsed_body["id"]

      get "/videos/#{asset.token}/tracks/#{track_id}"
      expect(response.status).to eq(200)
      expect(response.body).to include("Hello Discourse!")
    end

    it "takes a track on a site that does not let its members upload such files" do
      sign_in(user)
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)
      SiteSetting.authorized_extensions = "jpg|png"

      post "/videos/#{asset.token}/tracks.json",
           params: {
             language: "en",
             label: "English",
             content: "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nHello\n",
           }

      expect(response.status).to eq(200)
      expect(asset.video_tracks.first.upload.extension).to eq("vtt")
    end

    it "refuses a track larger than an attachment may be" do
      sign_in(user)
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)
      SiteSetting.max_attachment_size_kb = 1

      post "/videos/#{asset.token}/tracks.json",
           params: {
             language: "en",
             label: "English",
             content: "WEBVTT\n\n#{"a" * 2048}",
           }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("upload.attachments.too_large_humanized", max_size: "1 KB"),
      )
      expect(asset.video_tracks.count).to eq(0)
    end

    context "when a moderator captions the video of another user" do
      fab!(:moderator)

      let(:track_params) do
        {
          language: "en",
          label: "English",
          content: "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nHi\n",
        }
      end

      before { sign_in(moderator) }

      it "takes the track for a video the moderator may watch" do
        upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
        asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)

        post "/videos/#{asset.token}/tracks.json", params: track_params

        expect(response.status).to eq(200)
        expect(asset.video_tracks.count).to eq(1)
      end
    end

    it "enforces login_required and prevent_anons_from_downloading_files on tracks" do
      sign_in(user)
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)
      post "/videos/#{asset.token}/tracks.json",
           params: {
             language: "en",
             label: "English",
             content: "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nHello\n",
           }
      track_id = response.parsed_body["id"]

      reset!

      SiteSetting.login_required = true
      get "/videos/#{asset.token}/tracks/#{track_id}"
      expect(response.status).to eq(302)

      sign_in(user)
      get "/videos/#{asset.token}/tracks/#{track_id}"
      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to eq("private, no-store")

      reset!
      SiteSetting.login_required = false
      SiteSetting.prevent_anons_from_downloading_files = true
      get "/videos/#{asset.token}/tracks/#{track_id}"
      expect(response.status).to eq(403)
    end

    it "rejects an unknown track kind or a malformed language tag" do
      sign_in(user)
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)
      vtt = "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nHello\n"

      post "/videos/#{asset.token}/tracks.json",
           params: {
             language: "en",
             label: "English",
             kind: "bogus",
             content: vtt,
           }
      expect(response.status).to eq(400)

      post "/videos/#{asset.token}/tracks.json",
           params: {
             language: "../en",
             label: "English",
             content: vtt,
           }
      expect(response.status).to eq(400)
      expect(asset.video_tracks.count).to eq(0)
    end
  end

  describe "provider webhooks" do
    it "has nothing at the address of a provider that sends no webhooks" do
      provider = VideoProvider.create!(name: "Worker", adapter: "remote_transcoder")

      post "/videos/webhooks/#{provider.id}", params: "{}"

      expect(response.status).to eq(404)
    end

    context "when AWS says that a MediaConvert job is done" do
      fab!(:provider) do
        VideoProvider.create!(
          name: "MediaConvert",
          adapter: "aws_mediaconvert",
          credentials: {
            webhook_secret: "eventbridge_secret",
          },
        )
      end
      fab!(:asset) do
        SiteSetting.authorized_extensions = "mp4"
        Fabricate(
          :video_asset,
          video_provider: provider,
          state: :processing,
          external_job_id: "job_1",
        )
      end

      let(:secret) { "eventbridge_secret" }

      def receive_webhook
        post "/videos/webhooks/#{provider.id}",
             params: {
               detail: {
                 status: "COMPLETE",
                 jobId: "job_1",
                 userMetadata: {
                   discourse_video_token: asset.token,
                 },
               },
             }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
               "X-Discourse-Video-Webhook-Secret" => secret,
             }
      end

      it "leaves finishing the video to the job that asks after it" do
        receive_webhook

        expect(response.status).to eq(200)
        expect(asset.reload).to be_state_processing
        expect_job_enqueued(
          job: :poll_video_asset_status,
          args: {
            video_asset_id: asset.id,
            attempt: 0,
          },
        )
      end

      context "when the request has another secret" do
        let(:secret) { "guessed" }

        it "is refused" do
          receive_webhook

          expect(response.status).to eq(403)
          expect_not_enqueued_with(job: :poll_video_asset_status)
        end
      end
    end

    it "verifies Mux webhook signatures and rejects tampered payloads" do
      provider =
        VideoProvider.create!(
          name: "Mux WH",
          adapter: "mux",
          credentials: {
            token_id: "id",
            token_secret: "sec",
            webhook_secret: "wh_secret_99",
          },
        )
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :processing)

      payload = {
        type: "video.asset.ready",
        data: {
          id: "mux_asset_77",
          passthrough: asset.token,
          duration: 14.5,
          playback_ids: [{ id: "mux_pb_77", policy: "public" }],
          tracks: [
            { type: "video", max_width: 1920, max_height: 1080, max_frame_rate: 60.0 },
            { type: "audio" },
          ],
        },
      }.to_json

      ts = Time.now.to_i.to_s
      bad_sig = "t=#{ts},v1=deadbeef"
      post "/videos/webhooks/#{provider.id}",
           params: payload,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "Mux-Signature" => bad_sig,
           }
      expect(response.status).to eq(403)

      stub_request(:get, "https://image.mux.com/mux_pb_77/thumbnail.jpg").to_return(status: 404)
      good_sig =
        "t=#{ts},v1=#{VideoPlatform::HmacSigner.sign_request(secret: "wh_secret_99", timestamp: ts, payload: payload)}"
      post "/videos/webhooks/#{provider.id}",
           params: payload,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "Mux-Signature" => good_sig,
           }
      expect(response.status).to eq(200)
      expect(asset.reload.state).to eq("ready")
      expect(asset.external_playback_id).to eq("mux_pb_77")
      expect(asset.width).to eq(1920)
      expect(asset.duration_ms).to eq(14_500)
    end

    it "rejects webhooks for a provider that has no webhook secret" do
      provider =
        VideoProvider.create!(
          name: "Mux no secret",
          adapter: "mux",
          credentials: {
            token_id: "id",
            token_secret: "sec",
          },
        )
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :processing)

      post "/videos/webhooks/#{provider.id}",
           params: { type: "video.asset.errored", data: { passthrough: asset.token } }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(403)
      expect(asset.reload).to be_state_processing
    end

    it "ignores a signed webhook that names another provider's asset" do
      provider =
        VideoProvider.create!(
          name: "Mux A",
          adapter: "mux",
          credentials: {
            token_id: "id",
            token_secret: "sec",
            webhook_secret: "wh_secret_a",
          },
        )
      other_provider = VideoProvider.create!(name: "Mux B", adapter: "mux")
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: other_provider, state: :ready)

      payload = { type: "video.asset.errored", data: { passthrough: asset.token } }.to_json
      ts = Time.now.to_i.to_s
      signature =
        VideoPlatform::HmacSigner.sign_request(secret: "wh_secret_a", timestamp: ts, payload:)
      post "/videos/webhooks/#{provider.id}",
           params: payload,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "Mux-Signature" => "t=#{ts},v1=#{signature}",
           }

      expect(response.parsed_body["reason"]).to eq("asset_not_found")
      expect(asset.reload).to be_state_ready
    end

    it "does not reopen a ready asset when a progress event arrives late" do
      provider =
        VideoProvider.create!(
          name: "Mux late",
          adapter: "mux",
          credentials: {
            token_id: "id",
            token_secret: "sec",
            webhook_secret: "wh_secret_late",
          },
        )
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :ready,
          external_upload_id: "mux_up_1",
        )

      payload = {
        type: "video.upload.asset_created",
        data: {
          id: "mux_up_1",
          asset_id: "mux_asset_1",
        },
      }.to_json
      ts = Time.now.to_i.to_s
      signature =
        VideoPlatform::HmacSigner.sign_request(secret: "wh_secret_late", timestamp: ts, payload:)
      post "/videos/webhooks/#{provider.id}",
           params: payload,
           headers: {
             "CONTENT_TYPE" => "application/json",
             "Mux-Signature" => "t=#{ts},v1=#{signature}",
           }

      expect(response.status).to eq(200)
      expect(asset.reload).to be_state_ready
    end

    context "when Cloudflare Stream sends them" do
      fab!(:provider) do
        VideoProvider.create!(
          name: "Cloudflare",
          adapter: "cloudflare_stream",
          config: {
            "account_id" => "acct_123",
            "customer_subdomain" => "customer-abc.cloudflarestream.com",
          },
          credentials: {
            api_token: "cf_tok_123",
            webhook_secret: "cf_wh_secret",
          },
        )
      end
      fab!(:asset) do
        SiteSetting.authorized_extensions = "mp4"
        Fabricate(
          :direct_video_asset,
          video_provider: provider,
          state: :processing,
          external_asset_id: "cf_uid_1",
        )
      end

      let(:payload) do
        {
          uid: "cf_uid_1",
          readyToStream: true,
          duration: 12.5,
          status: {
            state: "ready",
          },
          meta: {
            discourse_video_token: asset.token,
          },
        }.to_json
      end
      let(:signing_secret) { "cf_wh_secret" }
      let(:headers) do
        time = Time.now.to_i
        signature = OpenSSL::HMAC.hexdigest("SHA256", signing_secret, "#{time}.#{payload}")
        {
          "CONTENT_TYPE" => "application/json",
          "Webhook-Signature" => "time=#{time},sig1=#{signature}",
        }
      end

      it "makes the video a signed webhook says is ready playable" do
        post "/videos/webhooks/#{provider.id}", params: payload, headers: headers

        expect(response.status).to eq(200)
        expect(asset.reload).to have_attributes(
          state: "ready",
          duration_ms: 12_500,
          manifest_path: "https://customer-abc.cloudflarestream.com/cf_uid_1/manifest/video.m3u8",
        )
      end

      context "when a webhook is signed with another secret" do
        let(:signing_secret) { "guessed" }

        it "is refused" do
          post "/videos/webhooks/#{provider.id}", params: payload, headers: headers

          expect(response.status).to eq(403)
          expect(asset.reload).to be_state_processing
        end
      end
    end

    context "when a Bunny Stream library sends them" do
      fab!(:provider) do
        VideoProvider.create!(
          name: "Bunny",
          adapter: "bunny_stream",
          config: {
            "library_id" => "42",
            "cdn_hostname" => "vz-abc.b-cdn.net",
          },
          credentials: {
            api_key: "bunny_api",
            read_only_api_key: "bunny_read_only",
          },
        )
      end
      fab!(:asset) do
        SiteSetting.authorized_extensions = "mp4"
        Fabricate(
          :video_asset,
          video_provider: provider,
          state: :processing,
          external_asset_id: "bunny-guid-1",
        )
      end

      let(:payload) { { VideoLibraryId: 42, VideoGuid: "bunny-guid-1", Status: 3 }.to_json }
      let(:signing_key) { "bunny_read_only" }
      let(:headers) do
        {
          "CONTENT_TYPE" => "application/json",
          "X-BunnyStream-Signature-Version" => "v1",
          "X-BunnyStream-Signature-Algorithm" => "hmac-sha256",
          "X-BunnyStream-Signature" => OpenSSL::HMAC.hexdigest("SHA256", signing_key, payload),
        }
      end
      let!(:status_request) do
        stub_request(:get, "https://video.bunnycdn.com/library/42/videos/bunny-guid-1").to_return(
          status: 200,
          body: { guid: "bunny-guid-1", status: 3, encodeProgress: 40 }.to_json,
        )
      end

      it "asks the library what became of the video a signed webhook names" do
        post "/videos/webhooks/#{provider.id}", params: payload, headers: headers

        expect(response.status).to eq(200)
        expect(status_request).to have_been_requested
        expect(asset.reload).to have_attributes(state: "processing", progress_percent: 40)
      end

      context "when a webhook is signed with another key" do
        let(:signing_key) { "bunny_api" }

        it "turns it away without asking the library anything" do
          post "/videos/webhooks/#{provider.id}", params: payload, headers: headers

          expect(response.status).to eq(403)
          expect(status_request).not_to have_been_requested
        end
      end

      context "when the key that signs webhooks is not set" do
        before { provider.update!(credentials: { api_key: "bunny_api" }) }

        it "turns them away without asking the library anything" do
          post "/videos/webhooks/#{provider.id}", params: payload, headers: headers

          expect(response.status).to eq(403)
          expect(status_request).not_to have_been_requested
        end
      end
    end
  end

  describe "abuse limits and visibility guards" do
    let!(:provider) do
      VideoProvider.create!(
        name: "Mux Direct",
        adapter: "mux",
        is_default: true,
        enabled: true,
        credentials: {
          token_id: "tid",
          token_secret: "tsec",
        },
      )
    end

    it "blocks create_direct_upload for externally banned users and excessive pending uploads" do
      SiteSetting.video_platform_enabled = true
      SiteSetting.authorized_extensions = "mp4"
      sign_in(user)

      ExternalUploadManager.stubs(:user_banned?).with(user).returns(true)
      post "/videos/direct-uploads.json", params: { filename: "clip.mp4", filesize: 1000 }
      expect(response.status).to eq(403)

      ExternalUploadManager.stubs(:user_banned?).with(user).returns(false)
      VideosController::MAX_PENDING_DIRECT_UPLOADS.times do
        upload = Fabricate(:video_upload, user: user, url: "", skip_video_conversion: true)
        VideoAsset.create!(upload: upload, video_provider: provider, state: :pending_upload)
      end

      post "/videos/direct-uploads.json", params: { filename: "clip.mp4", filesize: 1000 }
      expect(response.status).to eq(429)
    end

    it "enqueues status polling in complete_direct_upload even if a webhook already moved state to processing" do
      SiteSetting.video_platform_enabled = true
      sign_in(user)
      upload = Fabricate(:video_upload, user: user, url: "", skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :processing)

      expect_enqueued_with(
        job: :poll_video_asset_status,
        args: {
          video_asset_id: asset.id,
          attempt: 1,
        },
      ) { post "/videos/direct-uploads/#{asset.token}/complete.json" }

      expect(response.status).to eq(200)
    end

    it "enforces track limit per asset and hides restricted uploads from unauthorized viewers" do
      sign_in(user)
      pm_post = Fabricate(:private_message_post)
      upload =
        Fabricate(
          :video_upload,
          user: pm_post.user,
          skip_video_conversion: true,
          access_control_post_id: pm_post.id,
        )
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)

      get "/videos/#{asset.token}/status.json"
      expect(response.status).to eq(403)

      sign_in(pm_post.user)
      stub_const(VideoTrack, :MAX_TRACKS_PER_ASSET, 0) do
        post "/videos/#{asset.token}/tracks.json",
             params: {
               language: "en",
               label: "English",
               content: "WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nHi\n",
             }
      end
      expect(response.status).to eq(422)
    end
  end
end
