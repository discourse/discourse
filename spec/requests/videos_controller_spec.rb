# frozen_string_literal: true

RSpec.describe VideosController do
  fab!(:user)
  fab!(:other_user, :user)

  before do
    extensions = SiteSetting.authorized_extensions.split("|")
    SiteSetting.authorized_extensions = (extensions | %w[mp4 mov jpg vtt]).join("|")
    SiteSetting.video_platform_enabled = true
  end

  describe "remote transcoder callback flow + Mode C secure playback" do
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

    it "completes presign -> local upload -> progress -> complete -> zero-rebake post serialization + Mode C playback" do
      SiteSetting.stubs(:secure_uploads?).returns(true)
      pm_topic = Fabricate(:private_message_topic, user: user)
      pm_post = Fabricate(:post, topic: pm_topic, user: user)

      upload =
        Fabricate(
          :video_upload,
          user: user,
          skip_video_conversion: true,
          secure: true,
          access_control_post_id: pm_post.id,
        )
      UploadReference.ensure_exist!(upload_ids: [upload.id], target: pm_post)
      pm_post.update_columns(cooked: "<div class=\"video-placeholder-container\"></div>")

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
             renditions: [{ height: 720, width: 1280, bitrate: 2_000_000, codec: "h264" }],
             total_output_bytes: 1_234_567,
           },
           headers: auth
      expect(response.status).to eq(200)
      expect(asset.reload.state).to eq("ready")

      # 6. Zero-rebake TopicView preloading + PostSerializer omits secure manifest_url
      topic_view = TopicView.new(pm_topic.id, user)
      serialized_post =
        PostSerializer
          .new(pm_post, scope: Guardian.new(user), root: false)
          .tap { |s| s.topic_view = topic_view }
          .as_json
      expect(serialized_post[:video_assets].size).to eq(1)
      expect(serialized_post[:video_assets].first[:token]).to eq(asset.token)
      expect(serialized_post[:video_assets].first[:secure]).to eq(true)
      expect(serialized_post[:video_assets].first[:manifest_url]).to be_nil

      # 7. Unauthorized user blocked from playback
      sign_in(other_user)
      post "/videos/#{asset.token}/playback.json"
      expect(response.status).to eq(403)

      # 8. Authorized user gets Mode C manifest_rewriter URL and can fetch rewritten manifests + segments
      sign_in(user)
      post "/videos/#{asset.token}/playback.json"
      expect(response.status).to eq(200)
      body = response.parsed_body
      expect(body["auth_mode"]).to eq("manifest_rewriter")
      expect(body["manifest_url"]).to include("/videos/#{asset.token}/manifest/master.m3u8?pt=")

      # Fetch master manifest (rewrites 720p/index.m3u8 with ?pt= token)
      master_uri = URI.parse(body["manifest_url"])
      get "#{master_uri.path}?#{master_uri.query}",
          headers: {
            "ACCEPT" => "application/vnd.apple.mpegurl, */*;q=0.8",
          }
      expect(response.status).to eq(200)
      expect(response.content_type).to include("application/vnd.apple.mpegurl")
      expect(response.body).to include("/videos/#{asset.token}/manifest/720p/index.m3u8?pt=")

      # Fetch variant manifest (rewrites seg_0001.m4s to local-media with ?pt= token)
      variant_line = response.body.lines.find { |l| l.include?("720p/index.m3u8") }.strip
      variant_uri = URI.parse(variant_line)
      get "#{variant_uri.path}?#{variant_uri.query}"
      expect(response.status).to eq(200)
      expect(response.body).to include("/videos/#{asset.token}/local-media/720p/seg_0001.m4s?pt=")

      # Fetch media segment using signed playback token without session cookies
      seg_line = response.body.lines.find { |l| l.include?("seg_0001.m4s") }.strip
      seg_uri = URI.parse(seg_line)
      sign_out
      get "#{seg_uri.path}?#{seg_uri.query}"
      expect(response.status).to eq(200)
      expect(response.body).to eq("FAKE_M4S_BYTES")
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

    it "has the files of a finished encode on S3 checked against the upload's security" do
      setup_s3
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :processing)
      cb_token = provider.adapter_instance.issue_callback_token(asset)

      post "/videos/transcoder/jobs/#{asset.token}/complete.json",
           params: {
             manifest_path: "master.m3u8",
           },
           headers: {
             "Authorization" => "Bearer #{cb_token}",
           }

      expect(response.status).to eq(200)
      expect(asset.reload).to be_state_ready
      expect_job_enqueued(job: :sync_video_asset_security, args: { video_asset_id: asset.id })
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

    context "when the site uses secure uploads" do
      let!(:create_upload) do
        stub_request(:post, "https://api.mux.com/video/v1/uploads").to_return(
          status: 201,
          body: { data: { id: "mux_up_9", url: "https://storage.googleapis.com/mux-9" } }.to_json,
        )
      end

      before do
        enable_secure_uploads
        sign_in(user)
      end

      it "has the provider restrict playback of a video sent from the composer" do
        mux_provider.update!(
          config: {
            "signing_key_id" => "kid_1",
          },
          credentials: mux_provider.credentials.merge("signing_private_key" => "key"),
        )

        post "/videos/direct-uploads.json",
             params: {
               filename: "demo.mov",
               filesize: 1024,
               for_private_message: true,
             }

        expect(response.status).to eq(200)
        expect(Upload.find(response.parsed_body["upload_id"])).to be_secure
        expect(
          create_upload.with do |request|
            JSON.parse(request.body).dig("new_asset_settings", "playback_policies") == ["signed"]
          end,
        ).to have_been_requested
      end

      it "refuses a video the provider could not restrict playback of" do
        expect {
          post "/videos/direct-uploads.json", params: { filename: "demo.mov", filesize: 1024 }
        }.not_to change { Upload.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("video_platform.errors.secure_playback_not_configured"),
        )
        expect(create_upload).not_to have_been_requested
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

  describe "#storyboard" do
    fab!(:provider) { Fabricate(:video_provider, is_default: true) }
    fab!(:private_post) do
      Fabricate(:post, topic: Fabricate(:private_message_topic, user: user), user: user)
    end
    fab!(:upload) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(
        :video_upload,
        user: user,
        skip_video_conversion: true,
        secure: true,
        access_control_post_id: private_post.id,
      )
    end
    fab!(:asset) do
      VideoAsset.create!(
        upload: upload,
        video_provider: provider,
        state: :ready,
        manifest_path: "master.m3u8",
        storyboard_vtt_path: "storyboard.vtt",
      )
    end

    let(:index) { "WEBVTT\n\n00:00:00.000 --> 00:00:04.000\nsprite_0.jpg#xywh=0,0,160,90\n" }
    let(:adapter) { provider.adapter_instance }

    before { asset.update!(storage_prefix: adapter.storage_prefix_for(asset)) }

    # The address a player is given, which carries what lets it be read without a session.
    def storyboard_path_for(reader, file: "storyboard.vtt")
      sign_in(reader)
      post "/videos/#{asset.token}/playback.json"
      address = URI.parse(response.parsed_body["storyboard_url"])
      sign_out

      "#{address.path.sub("storyboard.vtt", file)}?#{address.query}"
    end

    context "when the video is kept on a private bucket" do
      let(:bucket_address) { "https://s3-upload-bucket.s3.dualstack.us-west-1.amazonaws.com" }

      before { enable_secure_uploads }

      it "gives a player the storyboard at an address of the site" do
        expect(storyboard_path_for(user)).to start_with(
          "/videos/#{asset.token}/storyboard/storyboard.vtt?pt=",
        )
      end

      it "serves the index from the bucket" do
        stored = "#{bucket_address}/#{asset.storage_prefix}/storyboard.vtt"
        stub_request(:head, stored).to_return(status: 200)
        stub_request(:get, stored).to_return(status: 200, body: index)

        get storyboard_path_for(user)

        expect(response.status).to eq(200)
        expect(response.media_type).to eq("text/vtt")
        expect(response.body).to eq(index)
      end

      it "sends a sprite on to an address signed for that sprite" do
        get storyboard_path_for(user, file: "sprite_0.jpg")

        expect(response.status).to eq(302)
        expect(response.location).to start_with(
          "#{bucket_address}/#{asset.storage_prefix}/sprite_0.jpg?",
        )
        expect(response.location).to include("X-Amz-Signature=")
      end

      it "responds with 404 for a file that is no part of a storyboard" do
        get storyboard_path_for(user, file: "master.m3u8")

        expect(response.status).to eq(404)
      end

      it "responds with 403 for a reader who may not watch the video" do
        sign_in(other_user)

        get "/videos/#{asset.token}/storyboard/sprite_0.jpg"

        expect(response.status).to eq(403)
      end
    end

    context "when the video is kept on the site's own disk" do
      before do
        SiteSetting.stubs(:secure_uploads?).returns(true)
        adapter.write_local_storage_object(
          asset.storage_object_path("storyboard.vtt"),
          StringIO.new(index),
        )
        adapter.write_local_storage_object(
          asset.storage_object_path("sprite_0.jpg"),
          StringIO.new("SPRITE"),
        )
      end

      after { adapter.delete_storage_prefix(asset.storage_prefix) }

      it "serves the index and leads each sprite to its file" do
        get storyboard_path_for(user)
        expect(response.body).to eq(index)

        get storyboard_path_for(user, file: "sprite_0.jpg")
        expect(response.status).to eq(302)

        get response.location
        expect(response.status).to eq(200)
        expect(response.body).to eq("SPRITE")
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

      it "refuses the track for a video in a personal message the moderator is not part of" do
        enable_secure_uploads
        pm_post = Fabricate(:post, topic: Fabricate(:private_message_topic, user: user), user: user)
        upload =
          Fabricate(
            :video_upload,
            user: user,
            secure: true,
            access_control_post_id: pm_post.id,
            skip_video_conversion: true,
          )
        asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :ready)

        post "/videos/#{asset.token}/tracks.json", params: track_params

        expect(response.status).to eq(403)
        expect(asset.video_tracks.count).to eq(0)
      end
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

  describe "playback of a secure video through a CDN that checks a token" do
    fab!(:provider) do
      VideoProvider.create!(name: "Official S3", adapter: "aws_mediaconvert", is_default: true)
    end
    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      pm_post = Fabricate(:post, topic: Fabricate(:private_message_topic, user: user), user: user)
      upload =
        Fabricate(
          :video_upload,
          user: user,
          skip_video_conversion: true,
          secure: true,
          access_control_post_id: pm_post.id,
        )
      VideoAsset.create!(
        upload: upload,
        video_provider: provider,
        state: :ready,
        storage_prefix: "videos/ab/tok123",
        manifest_path: "hls/master.m3u8",
        fallback_mp4_path: "fallback.mp4",
      )
    end

    let(:playlist) { <<~M3U8 }
      #EXTM3U
      #EXT-X-MAP:URI="init.mp4"
      #EXTINF:4.0,
      seg_0001.m4s
      #EXT-X-ENDLIST
    M3U8

    def cdn_token_valid?(address)
      params = CGI.parse(URI.parse(address).query)
      VideoPlatform::HmacSigner.verify_cdn_path?(
        path_prefix: "/videos/ab/tok123/",
        secret: "edge_hmac_secret_123",
        token: params["token"].first,
        exp: params["exp"].first,
      )
    end

    before do
      enable_secure_uploads
      SiteSetting.s3_cdn_url = "https://cdn.example.com"
      SiteSetting.video_cdn_auth_mode = "hmac_query"
      SiteSetting.video_cdn_auth_secret = "edge_hmac_secret_123"
      sign_in(user)
    end

    it "puts the token on the address of each file a playlist names" do
      stored =
        "https://s3-upload-bucket.s3.dualstack.us-west-1.amazonaws.com/videos/ab/tok123/hls/720p/index.m3u8"
      stub_request(:head, stored).to_return(status: 200)
      stub_request(:get, stored).to_return(status: 200, body: playlist)

      post "/videos/#{asset.token}/playback.json"
      master = URI.parse(response.parsed_body["manifest_url"])
      expect(master.path).to eq("/videos/#{asset.token}/manifest/hls/master.m3u8")

      get "#{master.path.sub("master.m3u8", "720p/index.m3u8")}?#{master.query}"

      expect(response.status).to eq(200)
      segment = response.body.lines.map(&:strip).find { |line| line.include?("seg_0001.m4s") }
      expect(segment).to start_with(
        "https://cdn.example.com/videos/ab/tok123/hls/720p/seg_0001.m4s?",
      )
      expect(cdn_token_valid?(segment)).to eq(true)
    end

    it "puts the token on the address of the progressive file" do
      post "/videos/#{asset.token}/playback.json"

      fallback = response.parsed_body["fallback_mp4_url"]
      expect(fallback).to start_with("https://cdn.example.com/videos/ab/tok123/fallback.mp4?")
      expect(cdn_token_valid?(fallback)).to eq(true)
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
end
