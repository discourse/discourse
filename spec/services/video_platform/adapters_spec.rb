# frozen_string_literal: true

RSpec.describe VideoPlatform::Adapters do
  fab!(:user)

  before do
    extensions = SiteSetting.authorized_extensions.split("|")
    SiteSetting.authorized_extensions = (extensions | %w[mp4 mov jpg]).join("|")
  end

  describe VideoPlatform::Adapters::RemoteTranscoderAdapter do
    let!(:provider) do
      VideoProvider.create!(
        name: "FFmpeg Fleet",
        adapter: "remote_transcoder",
        config: {
          "worker_url" => "https://transcoder.example.com",
          "max_height" => 1080,
          "crf" => 22,
        },
        credentials: {
          shared_secret: "fleet_secret_123",
        },
      )
    end

    it "submits HMAC-signed v1 job payloads and verifies scoped callback tokens" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :queued)

      captured_headers = nil
      captured_body = nil

      stub_request(:post, "https://transcoder.example.com/v1/jobs").to_return do |req|
        captured_headers = req.headers
        captured_body = JSON.parse(req.body)
        { status: 202, body: { job_id: "job_remote_1" }.to_json }
      end

      expect(provider.adapter_instance.submit(asset)).to eq(true)
      expect(asset.reload.external_job_id).to eq("job_remote_1")
      expect(asset.storage_prefix).to include(asset.token)

      expect(captured_body["protocol_version"]).to eq("v1")
      expect(captured_body.dig("profile", "packaging")).to eq("cmaf_hls")
      expect(captured_body.dig("profile", "hdr_to_sdr")).to eq(true)
      expect(captured_body.dig("profile", "ladder_heights")).to eq([360, 720, 1080])

      sig = captured_headers["X-Discourse-Video-Signature"]
      ts = captured_headers["X-Discourse-Video-Timestamp"]
      expect(
        VideoPlatform::HmacSigner.verify_request?(
          secret: "fleet_secret_123",
          timestamp: ts,
          payload: "POST\n/v1/jobs\n#{captured_body.to_json}",
          signature: sig,
        ),
      ).to eq(true)
      expect(
        VideoPlatform::HmacSigner.verify_request?(
          secret: "fleet_secret_123",
          timestamp: ts,
          payload: "DELETE\n/v1/jobs/#{asset.token}\n#{captured_body.to_json}",
          signature: sig,
        ),
      ).to eq(false)

      cb_token = captured_body.dig("callbacks", "token")
      expect(
        provider.adapter_instance.verify_callback_token(cb_token, asset_token: asset.token),
      ).to be_present
      expect(
        provider.adapter_instance.verify_callback_token(cb_token, asset_token: "wrong"),
      ).to be_nil
    end

    it "defaults max_height to 2160 with the 360p-2160p ladder" do
      default_provider =
        VideoProvider.create!(
          name: "Default Fleet",
          adapter: "remote_transcoder",
          config: {
            "worker_url" => "https://transcoder.example.com",
          },
          credentials: {
            shared_secret: "fleet_secret_123",
          },
        )
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: default_provider, state: :queued)

      captured_body = nil
      stub_request(:post, "https://transcoder.example.com/v1/jobs").to_return do |req|
        captured_body = JSON.parse(req.body)
        { status: 202, body: { job_id: "job_remote_default" }.to_json }
      end

      expect(default_provider.adapter_instance.submit(asset)).to eq(true)
      expect(captured_body.dig("profile", "max_height")).to eq(2160)
      expect(captured_body.dig("profile", "ladder_heights")).to eq([360, 720, 1080, 1440, 2160])
    end

    it "refuses to submit without a shared secret" do
      provider.update!(credentials: {})
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :queued)

      expect { provider.adapter_instance.submit(asset) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end

    it "hands the worker a presigned source URL when uploads are on S3" do
      setup_s3
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      upload.update_columns(
        url: "#{Discourse.store.absolute_base_url}/original/1X/#{upload.sha1}.mp4",
      )
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :queued)

      input_url = nil
      stub_request(:post, "https://transcoder.example.com/v1/jobs").to_return do |req|
        input_url = JSON.parse(req.body).dig("input", "url")
        { status: 202, body: { job_id: "job_s3" }.to_json }
      end

      expect(provider.adapter_instance.submit(asset)).to eq(true)
      expect(input_url).to include("/original/1X/#{upload.sha1}.mp4").and include(
              "X-Amz-Signature=",
            )
    end

    it "does not report ready until the completion callback has recorded the outputs" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :processing,
          external_job_id: "job_remote_1",
        )
      stub_request(:get, "https://transcoder.example.com/v1/jobs/job_remote_1").to_return(
        status: 200,
        body: { state: "ready" }.to_json,
      )

      expect(provider.adapter_instance.poll_status(asset)[:state]).to eq(:processing)

      asset.update!(manifest_path: "hls/master.m3u8")
      expect(provider.adapter_instance.poll_status(asset)[:state]).to eq(:ready)
    end

    it "only accepts media files as worker outputs" do
      adapter = provider.adapter_instance

      expect(adapter.sanitize_relative_output_path("hls/v0/seg_1.m4s")).to eq("hls/v0/seg_1.m4s")
      expect(adapter.sanitize_relative_output_path("hls/index.html")).to be_nil
      expect(adapter.sanitize_relative_output_path("poster.svg")).to be_nil
      expect(adapter.sanitize_relative_output_path("../master.m3u8")).to be_nil
    end

    it "checks worker health and returns capabilities" do
      stub_request(:get, "https://transcoder.example.com/v1/health").to_return(
        status: 200,
        body: { protocol_version: "v1", encoders: %w[libx264 libsvtav1], queue_depth: 2 }.to_json,
      )

      result = provider.adapter_instance.test_connection
      expect(result[:ok]).to eq(true)
      expect(result[:encoders]).to eq(%w[libx264 libsvtav1])
      expect(result[:queue_depth]).to eq(2)
    end

    describe "#presign_outputs" do
      it "gives the worker every header an upload to S3 has to carry" do
        setup_s3
        upload = Fabricate(:video_upload, user:, skip_video_conversion: true)
        asset =
          VideoAsset.create!(
            upload:,
            video_provider: provider,
            state: :processing,
            storage_prefix: "videos/ab/abc123",
          )

        output =
          provider
            .adapter_instance
            .presign_outputs(
              asset,
              files: [{ "path" => "720p/seg_0001.m4s" }],
              callback_token: "callback_token",
            )
            .first

        expect(output[:url]).to include("X-Amz-SignedHeaders=content-type%3Bhost")
        expect(output[:headers]).to include(
          "Content-Type" => "video/iso.segment",
          "Cache-Control" => "public, max-age=31536000, immutable",
        )
      end
    end

    describe "#archive_source_upload" do
      it "tags an original kept on S3 for the bucket's archival rule" do
        setup_s3
        original = Fabricate(:upload_s3, extension: "mp4")
        tagging = "https:#{original.url}?tagging"
        stub_request(:get, tagging).to_return(
          status: 200,
          body: "<Tagging><TagSet></TagSet></Tagging>",
        )
        tagged =
          stub_request(:put, tagging).with(body: /discourse-video-archive/).to_return(status: 200)

        expect(provider.adapter_instance.archive_source_upload(original)).to eq(true)
        expect(tagged).to have_been_requested
      end
    end
  end

  describe VideoPlatform::Adapters::AwsMediaconvertAdapter do
    let!(:provider) do
      VideoProvider.create!(
        name: "AWS MediaConvert v2",
        adapter: "aws_mediaconvert",
        config: {
          "role_arn" => "arn:aws:iam::123456789012:role/MediaConvert",
          "region" => "us-east-1",
          "endpoint" => "https://abc.mediaconvert.us-east-1.amazonaws.com",
          "max_height" => 720,
          "dash_enabled" => true,
          "fallback_mp4_enabled" => true,
        },
        credentials: {
          webhook_secret: "eb_secret",
        },
      )
    end

    it "builds CMAF HLS+DASH QVBR ladder capped to max_height with FORCE_709 HDR tone-mapping and poster capture" do
      setup_s3
      SiteSetting.s3_upload_bucket = "discourse-bucket/site1"
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :queued,
          storage_prefix: "videos/ab/abc123",
        )

      settings =
        provider.adapter_instance.build_job_settings(
          input_s3_uri: "s3://discourse-bucket/site1/original/1X/test.mov",
          storage_prefix: "videos/ab/abc123",
          asset: asset,
        )

      cmaf_group = settings[:output_groups].find { |g| g[:name] == "CMAF" }
      expect(
        cmaf_group.dig(
          :output_group_settings,
          :cmaf_group_settings,
          :destination_settings,
          :s3_settings,
          :access_control,
          :canned_acl,
        ),
      ).to eq("PUBLIC_READ")
      expect(
        cmaf_group.dig(:output_group_settings, :cmaf_group_settings, :write_hls_manifest),
      ).to eq("ENABLED")
      expect(
        cmaf_group.dig(:output_group_settings, :cmaf_group_settings, :write_dash_manifest),
      ).to eq("ENABLED")
      expect(
        cmaf_group.dig(:output_group_settings, :cmaf_group_settings, :fragment_length),
      ).to be_present

      video_heights = cmaf_group[:outputs].filter_map { |o| o.dig(:video_description, :height) }
      expect(video_heights).to eq([360, 720])

      first_video = cmaf_group[:outputs].first[:video_description]
      expect(first_video.dig(:codec_settings, :h264_settings, :rate_control_mode)).to eq("QVBR")
      expect(
        first_video.dig(:video_preprocessors, :color_corrector, :color_space_conversion),
      ).to eq("FORCE_709")

      poster_group = settings[:output_groups].find { |g| g[:name] == "Poster" }
      expect(poster_group).to be_present
      expect(
        poster_group.dig(
          :output_group_settings,
          :file_group_settings,
          :destination_settings,
          :s3_settings,
          :access_control,
          :canned_acl,
        ),
      ).to eq("PUBLIC_READ")

      fallback_group = settings[:output_groups].find { |g| g[:name] == "FallbackMP4" }
      expect(fallback_group).to be_present
      expect(
        fallback_group.dig(
          :output_group_settings,
          :file_group_settings,
          :destination_settings,
          :s3_settings,
          :access_control,
          :canned_acl,
        ),
      ).to eq("PUBLIC_READ")

      SiteSetting.s3_use_acls = false
      no_acl_settings =
        provider.adapter_instance.build_job_settings(
          input_s3_uri: "s3://discourse-bucket/site1/original/1X/test.mov",
          storage_prefix: "videos/ab/abc123",
          asset: asset,
        )
      expect(
        no_acl_settings[:output_groups]
          .find { |g| g[:name] == "CMAF" }
          .dig(:output_group_settings, :cmaf_group_settings, :destination_settings),
      ).to be_nil
    end

    describe "#submit" do
      let(:endpoint) { "https://abc.mediaconvert.us-east-1.amazonaws.com/2017-08-29" }
      let(:asset) do
        upload = Fabricate(:video_upload, user:, skip_video_conversion: true)
        upload.update!(
          url: "#{Discourse.store.absolute_base_url}/site1/original/1X/#{upload.sha1}.mp4",
        )
        VideoAsset.create!(upload:, video_provider: provider, state: :queued)
      end
      let!(:create_job) do
        stub_request(:post, "#{endpoint}/jobs").to_return(
          status: 201,
          body: { job: { id: "job_1" } }.to_json,
        )
      end

      before do
        setup_s3
        SiteSetting.s3_upload_bucket = "discourse-bucket/site1"
      end

      def requested_settings
        settings = nil
        expect(
          create_job.with { |request| settings = JSON.parse(request.body)["settings"] },
        ).to have_been_requested
        settings
      end

      def requested_heights
        requested_settings["outputGroups"]
          .find { |group| group["name"] == "CMAF" }
          .fetch("outputs")
          .filter_map { |output| output.dig("videoDescription", "height") }
      end

      def requested_picture(group_name)
        requested_settings["outputGroups"]
          .find { |group| group["name"] == group_name }
          .dig("outputs", 0, "videoDescription")
          .slice("width", "height")
      end

      it "leaves out the renditions taller than the source" do
        stub_request(:post, "#{endpoint}/probe").to_return(
          status: 200,
          body: {
            probeResults: [
              {
                container: {
                  tracks: [
                    { trackType: "audio" },
                    { trackType: "video", videoProperties: { width: 854, height: 480 } },
                  ],
                },
              },
            ],
          }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(true)
        expect(requested_heights).to eq([360])
      end

      it "keeps the smallest rendition for a source smaller than all of them" do
        stub_request(:post, "#{endpoint}/probe").to_return(
          status: 200,
          body: {
            probeResults: [
              {
                container: {
                  tracks: [{ trackType: "video", videoProperties: { width: 320, height: 240 } }],
                },
              },
            ],
          }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(true)
        expect(requested_heights).to eq([360])
      end

      it "makes the poster and the single-file copy no larger than a small source" do
        stub_request(:post, "#{endpoint}/probe").to_return(
          status: 200,
          body: {
            probeResults: [
              {
                container: {
                  tracks: [{ trackType: "video", videoProperties: { width: 426, height: 240 } }],
                },
              },
            ],
          }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(true)
        expect(requested_picture("Poster")).to be_empty
        expect(requested_picture("FallbackMP4")).to be_empty
      end

      it "scales the poster and the single-file copy of a large source down" do
        stub_request(:post, "#{endpoint}/probe").to_return(
          status: 200,
          body: {
            probeResults: [
              {
                container: {
                  tracks: [{ trackType: "video", videoProperties: { width: 3840, height: 2160 } }],
                },
              },
            ],
          }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(true)
        expect(requested_picture("Poster")).to eq("width" => 1280)
        expect(requested_picture("FallbackMP4")).to eq("height" => 720)
      end

      it "notes that a source has no sound" do
        stub_request(:post, "#{endpoint}/probe").to_return(
          status: 200,
          body: {
            probeResults: [
              {
                container: {
                  tracks: [{ trackType: "video", videoProperties: { width: 854, height: 480 } }],
                },
              },
            ],
          }.to_json,
        )

        expect { provider.adapter_instance.submit(asset) }.to change {
          asset.reload.has_audio
        }.from(true).to(false)
      end

      it "encodes nothing of a source longer than the limit" do
        SiteSetting.video_max_duration_seconds = 60
        stub_request(:post, "#{endpoint}/probe").to_return(
          status: 200,
          body: {
            probeResults: [
              {
                container: {
                  duration: 120.5,
                  tracks: [{ trackType: "video", videoProperties: { width: 854, height: 480 } }],
                },
              },
            ],
          }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(false)
        expect(create_job).not_to have_been_requested
        expect(asset.reload).to have_attributes(
          state: "failed",
          error_code: "duration_exceeded",
          duration_ms: 120_500,
        )
      end

      it "encodes every rendition when the source cannot be measured" do
        stub_request(:post, "#{endpoint}/probe").to_return(
          status: 403,
          body: { message: "Not authorized to probe" }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(true)
        expect(requested_heights).to eq([360, 720])
        expect(requested_settings.dig("inputs", 0, "fileInput")).to eq(
          "s3://discourse-bucket/site1/original/1X/#{asset.upload.sha1}.mp4",
        )
        expect(asset.reload.has_audio).to eq(true)
      end

      context "with default max_height" do
        let(:default_provider) do
          VideoProvider.create!(
            name: "MediaConvert 4K",
            adapter: "aws_mediaconvert",
            config: {
              "role_arn" => "arn:aws:iam::123456789012:role/MediaConvert",
              "region" => "us-east-1",
              "endpoint" => "https://abc.mediaconvert.us-east-1.amazonaws.com",
            },
          )
        end

        it "includes 1440p and 2160p by default for 4K sources" do
          asset_4k =
            VideoAsset.create!(
              upload: Fabricate(:video_upload, user:, skip_video_conversion: true),
              video_provider: default_provider,
              state: :queued,
            )
          stub_request(:post, "#{endpoint}/probe").to_return(
            status: 200,
            body: {
              probeResults: [
                {
                  container: {
                    tracks: [
                      { trackType: "video", videoProperties: { width: 3840, height: 2160 } },
                    ],
                  },
                },
              ],
            }.to_json,
          )
          expect(default_provider.adapter_instance.submit(asset_4k)).to eq(true)
          expect(requested_heights).to eq([360, 720, 1080, 1440, 2160])
        end

        it "never upscales 1080p sources to 1440p or 2160p" do
          asset_1080p =
            VideoAsset.create!(
              upload: Fabricate(:video_upload, user:, skip_video_conversion: true),
              video_provider: default_provider,
              state: :queued,
            )
          stub_request(:post, "#{endpoint}/probe").to_return(
            status: 200,
            body: {
              probeResults: [
                {
                  container: {
                    tracks: [
                      { trackType: "video", videoProperties: { width: 1920, height: 1080 } },
                    ],
                  },
                },
              ],
            }.to_json,
          )
          expect(default_provider.adapter_instance.submit(asset_1080p)).to eq(true)
          expect(requested_heights).to eq([360, 720, 1080])
        end
      end
    end

    describe "#poll_status" do
      let(:endpoint) { "https://abc.mediaconvert.us-east-1.amazonaws.com/2017-08-29" }
      let(:bucket) { "https://s3-upload-bucket.s3.dualstack.us-west-1.amazonaws.com" }
      let(:asset) do
        upload = Fabricate(:video_upload, user:, skip_video_conversion: true)
        VideoAsset.create!(
          upload:,
          video_provider: provider,
          state: :processing,
          storage_prefix: "videos/ab/abc123",
          external_job_id: "job_1",
        )
      end
      let(:poster) { file_from_fixtures("logo.jpg").read }

      before do
        setup_s3
        stub_request(:get, "#{endpoint}/jobs/job_1").to_return(
          status: 200,
          body: {
            job: {
              id: "job_1",
              status: "COMPLETE",
              settings: {
                outputGroups: [{ name: "CMAF" }, { name: "Poster" }, { name: "FallbackMP4" }],
              },
              outputGroupDetails: [
                {
                  outputDetails: [
                    { durationInMs: 6000, videoDetails: { widthInPx: 640, heightInPx: 360 } },
                    { durationInMs: 5994 },
                  ],
                },
                {
                  outputDetails: [
                    { durationInMs: 10_000, videoDetails: { widthInPx: 1280, heightInPx: 722 } },
                  ],
                },
                {
                  outputDetails: [
                    { durationInMs: 6000, videoDetails: { widthInPx: 1278, heightInPx: 720 } },
                  ],
                },
              ],
            },
          }.to_json,
        )
        stub_request(:head, %r{#{bucket}/videos/ab/abc123/poster/}).to_return(
          status: 200,
          headers: {
            "Content-Type" => "image/jpeg",
          },
        )
        stub_request(:get, %r{#{bucket}/videos/ab/abc123/poster/}).to_return(
          status: 200,
          body: poster,
          headers: {
            "Content-Type" => "image/jpeg",
          },
        )
        stub_request(:put, %r{#{bucket}/original/}).to_return(
          status: 200,
          headers: {
            "ETag" => "\"etag\"",
          },
        )
      end

      it "lists the renditions a player picks between, not the poster or the single-file copy" do
        expect(provider.adapter_instance.poll_status(asset)).to include(state: :ready)

        expect(asset.reload).to have_attributes(
          state: "ready",
          width: 640,
          height: 360,
          duration_ms: 6000,
          renditions: [{ "width" => 640, "height" => 360, "codec" => "h264" }],
        )
      end

      it "takes the frame the job captured as the video's poster" do
        provider.adapter_instance.poll_status(asset)

        expect(asset.reload.poster_upload).to have_attributes(filesize: poster.bytesize)
      end

      it "rejects an overlong completed output, records usage, and enqueues cleanup" do
        SiteSetting.video_max_duration_seconds = 10
        stub_request(:get, "#{endpoint}/jobs/job_1").to_return(
          status: 200,
          body: {
            job: {
              id: "job_1",
              status: "COMPLETE",
              settings: {
                outputGroups: [{ name: "CMAF" }],
              },
              outputGroupDetails: [
                {
                  outputDetails: [
                    { durationInMs: 15_000, videoDetails: { widthInPx: 640, heightInPx: 360 } },
                  ],
                },
              ],
            },
          }.to_json,
        )

        expect_enqueued_with(
          job: :delete_video_asset_storage,
          args: {
            video_provider_id: provider.id,
            storage_prefix: "videos/ab/abc123",
          },
        ) do
          expect(provider.adapter_instance.poll_status(asset)).to include(
            state: :failed,
            error_code: "duration_exceeded",
          )
        end

        expect(asset.reload).to have_attributes(state: "failed", error_code: "duration_exceeded")
        expect(VideoUsageEvent.where(video_asset_id: asset.id, event_type: :encode).count).to eq(1)
      end
    end

    describe "#test_connection and endpoint/region validation" do
      it "checks connectivity against a cached endpoint" do
        setup_s3
        list_jobs =
          stub_request(
            :get,
            "https://abc.mediaconvert.us-east-1.amazonaws.com/2017-08-29/jobs?maxResults=1",
          ).to_return(status: 200, body: { jobs: [] }.to_json)

        result = provider.adapter_instance.test_connection

        expect(result[:ok]).to eq(true)
        expect(list_jobs).to have_been_requested
      end

      it "rejects non-AWS or non-HTTPS endpoints and invalid regions" do
        setup_s3
        provider.update_columns(
          config: provider.config.merge("endpoint" => "http://169.254.169.254"),
        )
        result = provider.adapter_instance.test_connection
        expect(result[:ok]).to eq(false)
        expect(result[:message]).to include("Invalid AWS MediaConvert endpoint")

        provider.update_columns(
          config:
            provider.config.merge(
              "endpoint" => "https://abc.mediaconvert.us-east-1.amazonaws.com",
              "region" => "us-east-1/evil",
            ),
        )
        result = provider.adapter_instance.test_connection
        expect(result[:ok]).to eq(false)
        expect(result[:message]).to include("Invalid AWS MediaConvert region")
      end
    end
  end

  describe VideoPlatform::Adapters::CloudflareStreamAdapter do
    let!(:provider) do
      VideoProvider.create!(
        name: "CF Stream",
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

    let(:adapter) { provider.adapter_instance }
    let(:asset) do
      upload = Fabricate(:video_upload, user:, skip_video_conversion: true, url: "")
      VideoAsset.create!(upload:, video_provider: provider, state: :pending_upload)
    end

    it "has the browser open its resumable upload through the site" do
      session = adapter.create_direct_upload(upload: asset.upload, asset:)

      expect(session).to include(
        upload_strategy: "tus",
        upload_url: "#{Discourse.base_url}/videos/direct-uploads/#{asset.token}/tus",
        chunk_size: 50.megabytes,
      )
      expect(asset.reload.external_upload_id).to be_nil
    end

    describe "#open_resumable_upload" do
      let(:tus_endpoint) do
        "https://api.cloudflare.com/client/v4/accounts/acct_123/stream?direct_user=true"
      end

      it "creates the video with the declared size and returns where its bytes go" do
        create_video =
          stub_request(:post, tus_endpoint).with(
            headers: {
              "Authorization" => "Bearer cf_tok_123",
              "Tus-Resumable" => "1.0.0",
              "Upload-Length" => asset.upload.filesize.to_s,
              "Upload-Metadata" => [
                "name #{Base64.strict_encode64(asset.upload.original_filename)}",
                "maxdurationseconds #{Base64.strict_encode64("3600")}",
              ].join(","),
            },
          ).to_return(
            status: 201,
            headers: {
              "Location" => "https://upload.cloudflarestream.com/tus/abc",
              "stream-media-id" => "cf_uid_99",
            },
          )

        expect(adapter.open_resumable_upload(asset)).to eq(
          "https://upload.cloudflarestream.com/tus/abc",
        )
        expect(create_video).to have_been_requested
        expect(asset.reload).to have_attributes(
          external_upload_id: "cf_uid_99",
          external_asset_id: "cf_uid_99",
          external_playback_id: "cf_uid_99",
        )
      end

      it "raises when the provider refuses" do
        stub_request(:post, tus_endpoint).to_return(status: 403)

        expect { adapter.open_resumable_upload(asset) }.to raise_error(
          StandardError,
          "Cloudflare Stream API error: HTTP 403",
        )
        expect(asset.reload.external_upload_id).to be_nil
      end
    end

    describe "#poll_status" do
      context "when the provider has the video ready" do
        let(:duration) { 30 }

        before do
          SiteSetting.video_max_duration_seconds = 60
          asset.update!(state: :processing, external_asset_id: "cf_uid_99")
          stub_request(
            :get,
            "https://api.cloudflare.com/client/v4/accounts/acct_123/stream/cf_uid_99",
          ).to_return(
            status: 200,
            body: {
              success: true,
              result: {
                uid: "cf_uid_99",
                readyToStream: true,
                duration:,
                status: {
                  state: "ready",
                },
              },
            }.to_json,
          )
        end

        it "makes the video ready" do
          Jobs::PollVideoAssetStatus.new.execute(video_asset_id: asset.id, attempt: 1)

          expect(asset.reload).to have_attributes(state: "ready", duration_ms: 30_000)
        end

        context "when its length is not known yet" do
          let(:duration) { -1 }

          it "records no length" do
            Jobs::PollVideoAssetStatus.new.execute(video_asset_id: asset.id, attempt: 1)

            expect(asset.reload).to have_attributes(state: "ready", duration_ms: nil)
          end
        end

        context "when the video is longer than the site allows" do
          let(:duration) { 61.5 }

          it "turns the video down and has the provider drop it" do
            Jobs::PollVideoAssetStatus.new.execute(video_asset_id: asset.id, attempt: 1)

            expect(asset.reload).to have_attributes(
              state: "failed",
              error_code: "duration_exceeded",
            )
            expect_job_enqueued(
              job: :delete_video_asset_storage,
              args: {
                video_provider_id: provider.id,
                external_asset_id: "cf_uid_99",
              },
            )
          end
        end
      end

      it "keeps the reason the provider gives for a video it could not encode" do
        asset.update!(state: :processing, external_asset_id: "cf_uid_99")
        stub_request(
          :get,
          "https://api.cloudflare.com/client/v4/accounts/acct_123/stream/cf_uid_99",
        ).to_return(
          status: 200,
          body: {
            success: true,
            result: {
              uid: "cf_uid_99",
              status: {
                state: "error",
                errorReasonCode: "ERR_NON_VIDEO",
                errorReasonText: "The file was not recognized as a valid video file.",
              },
            },
          }.to_json,
        )

        Jobs::PollVideoAssetStatus.new.execute(video_asset_id: asset.id, attempt: 1)

        expect(asset.reload).to have_attributes(
          state: "failed",
          error_code: "ERR_NON_VIDEO",
          error_message: "The file was not recognized as a valid video file.",
        )
      end
    end

    describe "#fetch_backup_source_url" do
      let(:downloads_url) do
        "https://api.cloudflare.com/client/v4/accounts/acct_123/stream/cf_uid_99/downloads"
      end
      let(:download_status) { "ready" }

      before do
        asset.update!(state: :ready, external_asset_id: "cf_uid_99")
        stub_request(:post, downloads_url).to_return(status: 200, body: { success: true }.to_json)
        stub_request(:get, downloads_url).to_return(
          status: 200,
          body: {
            success: true,
            result: {
              default: {
                status: download_status,
                url: "https://customer-abc.cloudflarestream.com/cf_uid_99/downloads/default.mp4",
                percentComplete: 100,
              },
            },
          }.to_json,
        )
      end

      it "returns the download once it is ready" do
        expect(adapter.fetch_backup_source_url(asset)).to eq(
          "https://customer-abc.cloudflarestream.com/cf_uid_99/downloads/default.mp4",
        )
      end

      context "when the download is still being prepared" do
        let(:download_status) { "inprogress" }

        it "returns nothing yet" do
          expect(adapter.fetch_backup_source_url(asset)).to be_nil
        end
      end
    end

    it "offers no storyboard or progressive file" do
      asset.update!(
        state: :ready,
        external_asset_id: "cf_uid_99",
        external_playback_id: "cf_uid_99",
      )

      expect(asset.public_storyboard_url).to be_nil
      expect(asset.public_fallback_mp4_url).to be_nil
    end

    it "rejects invalid account_id or customer_subdomain" do
      asset.update!(
        state: :ready,
        external_asset_id: "cf_uid_99",
        external_playback_id: "cf_uid_99",
      )
      provider.update_columns(config: provider.config.merge("account_id" => "acct/../../evil"))
      expect { adapter.test_connection }.not_to raise_error
      expect(adapter.test_connection[:ok]).to eq(false)
      expect { adapter.open_resumable_upload(asset) }.to raise_error(Discourse::InvalidParameters)

      provider.update_columns(
        config: {
          "account_id" => "acct_123",
          "customer_subdomain" => "bad..host/path",
        },
      )
      expect { adapter.public_manifest_url(asset) }.to raise_error(Discourse::InvalidParameters)
      expect(asset.public_manifest_url).to be_nil
    end

    it "ignores progress updates on already failed or ready assets even from stale instances" do
      asset.update!(state: :processing, progress_percent: 10)
      stale = VideoAsset.find(asset.id)
      asset.update!(state: :ready, progress_percent: 100)

      adapter.send(:record_progress!, stale, progress_percent: 42)
      expect(asset.reload).to have_attributes(state: "ready", progress_percent: 100)

      asset.update!(state: :failed, error_code: "duration_exceeded", progress_percent: 10)
      adapter.send(:record_progress!, stale, progress_percent: 55)
      expect(asset.reload).to have_attributes(state: "failed", progress_percent: 10)
    end

    it "ignores late error payloads when the asset is already ready" do
      asset.update!(state: :ready, external_asset_id: "cf_uid_99")
      stub_request(
        :get,
        "https://api.cloudflare.com/client/v4/accounts/acct_123/stream/cf_uid_99",
      ).to_return(
        status: 200,
        body: {
          success: true,
          result: {
            uid: "cf_uid_99",
            status: {
              state: "error",
              errorReasonCode: "ERR_LATE",
            },
          },
        }.to_json,
      )

      adapter.poll_status(asset)

      expect(asset.reload).to be_state_ready
      expect(asset.error_code).to be_nil
    end
  end

  describe VideoPlatform::Adapters::MuxAdapter do
    let!(:provider) do
      VideoProvider.create!(
        name: "Mux",
        adapter: "mux",
        backup_to_store: true,
        credentials: {
          token_id: "mux_id",
          token_secret: "mux_sec",
          webhook_secret: "mux_wh_sec",
        },
      )
    end

    it "creates direct upload with temporary master_access when backup_to_store is enabled and provides public playback URLs" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset = VideoAsset.create!(upload: upload, video_provider: provider, state: :pending_upload)

      stub_request(:post, "https://api.mux.com/video/v1/uploads").to_return do |req|
        body = JSON.parse(req.body)
        expect(body.dig("new_asset_settings", "master_access")).to eq("temporary")
        expect(body.dig("new_asset_settings", "playback_policies")).to eq(["public"])
        {
          status: 201,
          body: {
            data: {
              id: "mux_up_1",
              url: "https://storage.googleapis.com/mux-upload",
            },
          }.to_json,
        }
      end

      session = provider.adapter_instance.create_direct_upload(upload: upload, asset: asset)
      expect(session[:upload_url]).to eq("https://storage.googleapis.com/mux-upload")

      asset.update!(state: :ready, external_playback_id: "pb_123")
      expect(asset.public_manifest_url).to eq("https://stream.mux.com/pb_123.m3u8")
      expect(asset.public_storyboard_url).to eq("https://image.mux.com/pb_123/storyboard.vtt")
    end

    it "ignores late error webhooks when the asset is already ready" do
      upload = Fabricate(:video_upload, user: user, skip_video_conversion: true)
      asset =
        VideoAsset.create!(
          upload: upload,
          video_provider: provider,
          state: :ready,
          external_asset_id: "mux_asset_late",
        )
      payload = {
        type: "video.asset.errored",
        data: {
          id: "mux_asset_late",
          errors: {
            type: "invalid_input",
            messages: ["late error"],
          },
        },
      }.to_json
      ts = Time.now.to_i.to_s
      sig = VideoPlatform::HmacSigner.sign_request(secret: "mux_wh_sec", timestamp: ts, payload:)
      request =
        ActionDispatch::TestRequest.create(
          "RAW_POST_DATA" => payload,
          "HTTP_MUX_SIGNATURE" => "t=#{ts},v1=#{sig}",
        )

      result = provider.adapter_instance.handle_webhook(request:)

      expect(result).to eq(handled: false, reason: "already_ready")
      expect(asset.reload).to be_state_ready
      expect(asset.error_code).to be_nil
    end
  end

  describe VideoPlatform::Adapters::MuxAdapter, "#poll_status" do
    subject(:poll_status) { asset.adapter_instance.poll_status(asset) }

    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:direct_video_asset, state: :processing, external_asset_id: "mux_asset_1")
    end

    let(:duration) { 30.0 }

    before do
      SiteSetting.video_max_duration_seconds = 60
      stub_request(:get, "https://api.mux.com/video/v1/assets/mux_asset_1").to_return(
        status: 200,
        body: {
          data: {
            id: "mux_asset_1",
            status: "ready",
            duration:,
            playback_ids: [{ id: "pb_public", policy: "public" }],
          },
        }.to_json,
      )
      stub_request(:get, "https://image.mux.com/pb_public/thumbnail.jpg").to_return(status: 404)
    end

    it "makes the video ready" do
      expect(poll_status).to include(state: :ready)

      expect(asset.reload).to have_attributes(state: "ready", duration_ms: 30_000)
    end

    it "records the encode once when the video is found ready twice at the same moment" do
      found_ready_meanwhile = false
      stub_request(:get, "https://api.mux.com/video/v1/assets/mux_asset_1").to_return do
        if !found_ready_meanwhile
          found_ready_meanwhile = true
          other = VideoAsset.find(asset.id)
          other.adapter_instance.poll_status(other)
        end
        {
          status: 200,
          body: {
            data: {
              id: "mux_asset_1",
              status: "ready",
              duration:,
              playback_ids: [{ id: "pb_public", policy: "public" }],
            },
          }.to_json,
        }
      end

      poll_status

      expect(VideoUsageEvent.where(video_asset_id: asset.id, event_type: :encode).count).to eq(1)
    end

    context "when the video is longer than the site allows" do
      let(:duration) { 61.5 }

      it "turns the video down and has the provider drop it" do
        expect_enqueued_with(
          job: :delete_video_asset_storage,
          args: {
            video_provider_id: asset.video_provider_id,
            external_asset_id: "mux_asset_1",
          },
        ) { expect(poll_status).to include(state: :failed, error_code: "duration_exceeded") }

        expect(asset.reload).to have_attributes(
          state: "failed",
          error_code: "duration_exceeded",
          external_playback_id: nil,
        )
      end
    end
  end

  describe VideoPlatform::Adapters::MuxAdapter, "#fetch_backup_source_url" do
    subject(:backup_source_url) { asset.adapter_instance.fetch_backup_source_url(asset) }

    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:direct_video_asset, state: :ready, external_asset_id: "mux_asset_1")
    end

    let(:master) { { status: "ready", url: "https://master.mux.com/mux_asset_1/master.mp4" } }
    let!(:request_master) do
      stub_request(:put, "https://api.mux.com/video/v1/assets/mux_asset_1/master-access").with(
        body: { master_access: "temporary" }.to_json,
      ).to_return(status: 200, body: { data: { id: "mux_asset_1" } }.to_json)
    end

    before do
      stub_request(:get, "https://api.mux.com/video/v1/assets/mux_asset_1").to_return(
        status: 200,
        body: { data: { id: "mux_asset_1", master: } }.to_json,
      )
    end

    it "asks for the master and returns it once it is ready" do
      expect(backup_source_url).to eq("https://master.mux.com/mux_asset_1/master.mp4")
      expect(request_master).to have_been_requested
    end

    context "when the master is still being prepared" do
      let(:master) { { status: "preparing" } }

      it "returns nothing yet" do
        expect(backup_source_url).to be_nil
      end
    end
  end

  describe VideoPlatform::Adapters::MuxAdapter, "#delete_remote" do
    subject(:delete_remote) do
      Fabricate(:direct_video_provider).adapter_instance.delete_remote(
        storage_prefix: nil,
        external_asset_id:,
        external_upload_id: "mux_up_1",
      )
    end

    let(:external_asset_id) { nil }
    let!(:delete_asset) do
      stub_request(:delete, "https://api.mux.com/video/v1/assets/mux_asset_1").to_return(
        status: 204,
      )
    end

    it "cancels an upload that is still waiting for its file" do
      cancel =
        stub_request(:put, "https://api.mux.com/video/v1/uploads/mux_up_1/cancel").to_return(
          status: 200,
          body: { data: { id: "mux_up_1", status: "cancelled" } }.to_json,
        )

      expect(delete_remote).to eq(true)
      expect(cancel).to have_been_requested
      expect(delete_asset).not_to have_been_requested
    end

    it "deletes the video an upload became once it can no longer be cancelled" do
      stub_request(:put, "https://api.mux.com/video/v1/uploads/mux_up_1/cancel").to_return(
        status: 403,
        body: { error: { messages: ["Cancellation no longer possible"] } }.to_json,
      )
      stub_request(:get, "https://api.mux.com/video/v1/uploads/mux_up_1").to_return(
        status: 200,
        body: {
          data: {
            id: "mux_up_1",
            status: "asset_created",
            asset_id: "mux_asset_1",
          },
        }.to_json,
      )

      expect(delete_remote).to eq(true)
      expect(delete_asset).to have_been_requested
    end

    it "fails when the upload can neither be cancelled nor looked up, as a video may exist" do
      stub_request(:put, "https://api.mux.com/video/v1/uploads/mux_up_1/cancel").to_return(
        status: 503,
      )
      stub_request(:get, "https://api.mux.com/video/v1/uploads/mux_up_1").to_return(status: 503)

      expect { delete_remote }.to raise_error(StandardError, /Mux API error: HTTP 503/)
    end

    it "has nothing left to delete when Mux no longer has the upload" do
      stub_request(:put, "https://api.mux.com/video/v1/uploads/mux_up_1/cancel").to_return(
        status: 404,
      )
      stub_request(:get, "https://api.mux.com/video/v1/uploads/mux_up_1").to_return(status: 404)

      expect(delete_remote).to eq(true)
      expect(delete_asset).not_to have_been_requested
    end

    context "when the video is already known" do
      let(:external_asset_id) { "mux_asset_1" }

      it "deletes it without looking at the upload" do
        expect(delete_remote).to eq(true)
        expect(delete_asset).to have_been_requested
      end
    end
  end

  describe VideoPlatform::Adapters::BunnyStreamAdapter do
    let!(:provider) do
      VideoProvider.create!(
        name: "Bunny",
        adapter: "bunny_stream",
        config: {
          "library_id" => "42",
          "cdn_hostname" => "vz-abc.b-cdn.net",
        },
        credentials: {
          api_key: "bunny_api",
        },
      )
    end

    it "signs the direct upload the browser sends" do
      upload = Fabricate(:video_upload, user:, skip_video_conversion: true)
      asset = VideoAsset.create!(upload:, video_provider: provider, state: :pending_upload)
      stub_request(:post, "https://video.bunnycdn.com/library/42/videos").to_return(
        status: 200,
        body: { guid: "bunny-guid-1" }.to_json,
      )

      freeze_time
      session = provider.adapter_instance.create_direct_upload(upload:, asset:)

      expires = 2.hours.from_now.to_i
      expect(session).to include(
        upload_strategy: "tus",
        upload_url: "https://video.bunnycdn.com/tusupload",
        headers: {
          "AuthorizationSignature" => Digest::SHA256.hexdigest("42bunny_api#{expires}bunny-guid-1"),
          "AuthorizationExpire" => expires.to_s,
          "VideoId" => "bunny-guid-1",
          "LibraryId" => "42",
        },
      )
    end

    it "returns public manifest and fallback MP4 URLs" do
      upload = Fabricate(:video_upload, user:, skip_video_conversion: true, url: "")
      asset =
        VideoAsset.create!(
          upload:,
          video_provider: provider,
          state: :ready,
          external_asset_id: "bunny-guid-1",
          external_playback_id: "bunny-guid-1",
        )

      expect(asset.public_manifest_url).to eq("https://vz-abc.b-cdn.net/bunny-guid-1/playlist.m3u8")
      expect(asset.public_fallback_mp4_url).to eq(
        "https://vz-abc.b-cdn.net/bunny-guid-1/play_720p.mp4",
      )
    end

    describe "#poll_status" do
      let(:asset) do
        VideoAsset.create!(
          upload: Fabricate(:video_upload, user:, skip_video_conversion: true),
          video_provider: provider,
          state: :processing,
          external_asset_id: "bunny-guid-1",
        )
      end

      before do
        SiteSetting.video_max_duration_seconds = 60
        stub_request(:get, "https://video.bunnycdn.com/library/42/videos/bunny-guid-1").to_return(
          status: 200,
          body: { guid: "bunny-guid-1", status: 4, length: 75 }.to_json,
        )
      end

      it "turns down a video longer than the site allows and has the provider drop it" do
        expect_enqueued_with(
          job: :delete_video_asset_storage,
          args: {
            video_provider_id: provider.id,
            external_asset_id: "bunny-guid-1",
          },
        ) do
          expect(provider.adapter_instance.poll_status(asset)).to include(
            state: :failed,
            error_code: "duration_exceeded",
          )
        end

        expect(asset.reload).to have_attributes(state: "failed", duration_ms: 75_000)
      end

      it "names the site when it fetches the poster, as a library can ask of every request" do
        SiteSetting.video_max_duration_seconds = 600
        poster =
          stub_request(:get, "https://vz-abc.b-cdn.net/bunny-guid-1/thumbnail.jpg").with(
            headers: {
              "Referer" => "#{Discourse.base_url}/",
            },
          ).to_return(
            status: 200,
            body: File.binread(file_from_fixtures("logo.jpg")),
            headers: {
              "Content-Type" => "image/jpeg",
            },
          )

        provider.adapter_instance.poll_status(asset)

        expect(poster).to have_been_requested
        expect(asset.reload.poster_upload).to be_present
      end
    end

    describe "#submit" do
      let(:asset) do
        VideoAsset.create!(
          upload: Fabricate(:video_upload, user:, skip_video_conversion: true),
          video_provider: provider,
          state: :queued,
        )
      end

      it "follows the video the provider says it fetched" do
        stub_request(:post, "https://video.bunnycdn.com/library/42/videos/fetch").to_return(
          status: 200,
          body: { success: true, message: "OK", statusCode: 200, id: "bunny-guid-2" }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(true)
        expect(asset.reload).to have_attributes(
          state: "processing",
          external_asset_id: "bunny-guid-2",
        )
      end

      it "fails when the provider does not say which video it fetched" do
        stub_request(:post, "https://video.bunnycdn.com/library/42/videos/fetch").to_return(
          status: 200,
          body: { success: true, message: "OK", statusCode: 200 }.to_json,
        )

        expect(provider.adapter_instance.submit(asset)).to eq(false)
        expect(asset.reload).to have_attributes(state: "failed", error_code: "bunny_error")
      end
    end

    it "rejects invalid library_id or cdn_hostname" do
      provider.update_columns(config: provider.config.merge("library_id" => "42/evil"))
      expect(provider.adapter_instance.test_connection[:ok]).to eq(false)

      provider.update_columns(config: { "library_id" => "42", "cdn_hostname" => "bad..host/path" })
      asset =
        VideoAsset.create!(
          upload: Fabricate(:video_upload, user:, skip_video_conversion: true),
          video_provider: provider,
          state: :ready,
          external_playback_id: "bunny-guid-1",
        )
      expect { provider.adapter_instance.public_manifest_url(asset) }.to raise_error(
        Discourse::InvalidParameters,
      )
      expect(asset.public_manifest_url).to be_nil
    end

    it "rejects non-image or oversized posters in local storage" do
      asset =
        VideoAsset.create!(
          upload: Fabricate(:video_upload, user:, skip_video_conversion: true),
          video_provider: provider,
          state: :processing,
          storage_prefix: "uploads/default/videos/aa/poster_guard",
        )
      local_dir = File.join(Discourse.store.public_dir, "uploads/default/videos/aa/poster_guard")
      FileUtils.mkdir_p(local_dir)
      File.binwrite(File.join(local_dir, "video.mp4"), "not-an-image")
      expect(provider.adapter_instance.import_poster_from_storage(asset, "video.mp4")).to be_nil

      File.binwrite(File.join(local_dir, "huge.jpg"), "huge")
      File.stubs(:size).with(File.join(local_dir, "huge.jpg")).returns(20.megabytes)
      expect(provider.adapter_instance.import_poster_from_storage(asset, "huge.jpg")).to be_nil
    ensure
      FileUtils.rm_rf(
        File.join(Discourse.store.public_dir, "uploads/default/videos/aa/poster_guard"),
      )
    end
  end
end
