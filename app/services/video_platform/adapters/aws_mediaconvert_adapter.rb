# frozen_string_literal: true

require "aws-sdk-mediaconvert"

module VideoPlatform
  module Adapters
    # Rebuilt AWS MediaConvert v2 adapter:
    # - CMAF fMP4 + HLS (and optional DASH) sharing one segment set
    # - QVBR ABR ladder capped to configured max height (never upscales)
    # - HDR -> SDR tone-mapping (FORCE_709)
    # - Silent video safe audio selector
    # - Direct output to final storage_prefix (no temp copy/delete)
    # - Frame capture poster output group + optional 720p progressive MP4 fallback
    # - EventBridge webhook completion + bounded polling fallback
    class AwsMediaconvertAdapter < BaseAdapter
      ADAPTER_NAME = "aws_mediaconvert"
      LADDER_GROUP_NAME = "CMAF"
      VALID_REGION_REGEX = /\A[a-z0-9-]+\z/
      VALID_ENDPOINT_HOST_REGEX =
        /\A[a-z0-9.-]+\.mediaconvert\.[a-z0-9-]+\.amazonaws\.com(?:\.cn)?\z/i

      LADDER_PROFILES = {
        360 => {
          max_bitrate: 900_000,
          qvbr_quality: 7,
          audio_bitrate: 96_000,
        },
        540 => {
          max_bitrate: 1_800_000,
          qvbr_quality: 7,
          audio_bitrate: 128_000,
        },
        720 => {
          max_bitrate: 3_200_000,
          qvbr_quality: 8,
          audio_bitrate: 128_000,
        },
        1080 => {
          max_bitrate: 5_500_000,
          qvbr_quality: 8,
          audio_bitrate: 128_000,
        },
        1440 => {
          max_bitrate: 9_500_000,
          qvbr_quality: 8,
          audio_bitrate: 160_000,
        },
        2160 => {
          max_bitrate: 16_000_000,
          qvbr_quality: 8,
          audio_bitrate: 192_000,
        },
      }.freeze

      def self.storage_mode
        :discourse_store
      end

      def self.capabilities
        {
          hls_cmaf: true,
          dash: true,
          progressive_mp4: true,
          storyboard: false,
          auto_captions: false,
          hdr_tonemap: true,
          av1: false,
          direct_upload: false,
          backup_export: false,
          webhooks: true,
        }
      end

      def self.config_schema
        [
          { key: "role_arn", type: "string", required: true },
          { key: "region", type: "string", required: false },
          { key: "endpoint", type: "url", required: false },
          { key: "queue_arn", type: "string", required: false },
          { key: "max_height", type: "integer", default: DEFAULT_MAX_HEIGHT },
          { key: "dash_enabled", type: "boolean", default: false },
          { key: "fallback_mp4_enabled", type: "boolean", default: true },
        ]
      end

      def self.credential_fields
        [
          { key: "access_key_id", required: false, secret: false },
          { key: "secret_access_key", required: false, secret: true },
          { key: "webhook_secret", required: false, secret: true },
        ]
      end

      def validate_config(errors)
        region = config_value("region")
        validate_region!(region) if region.present?
        endpoint = config_value("endpoint")
        validate_endpoint!(endpoint) if endpoint.present?
      rescue Discourse::InvalidParameters => e
        errors.add(:config, e.message)
      end

      def submit(asset)
        unless Discourse.store.external?
          raise Discourse::InvalidParameters.new("S3 uploads must be enabled for AWS MediaConvert")
        end
        if role_arn.blank?
          raise Discourse::InvalidParameters.new("MediaConvert role_arn is required")
        end

        prefix = asset.storage_prefix.presence || storage_prefix_for(asset)
        asset.update!(storage_prefix: prefix, state: :queued, started_at: Time.zone.now)

        input_s3_uri = build_input_s3_uri(asset.upload)
        source = probe_source(input_s3_uri)
        # Measured before a job exists, so a video over the limit is never encoded.
        if reject_overlong!(asset, (source&.duration.to_f * 1000).round, record_usage: false)
          return false
        end

        tracks = source&.tracks.to_a
        # A source with no sound still comes out with an audio rendition, of silence.
        asset.update!(has_audio: tracks.any? { |track| track.track_type == "audio" }) if source
        picture = tracks.filter_map(&:video_properties).max_by { |video| video.height.to_i }

        settings =
          build_job_settings(
            input_s3_uri: input_s3_uri,
            storage_prefix: prefix,
            asset: asset,
            source_height: picture&.height,
            source_width: picture&.width,
          )

        job_params = {
          role: role_arn,
          settings: settings,
          status_update_interval: "SECONDS_10",
          user_metadata: {
            "discourse_video_token" => asset.token,
            "discourse_upload_id" => asset.upload_id.to_s,
            "discourse_provider_id" => provider.id.to_s,
            "discourse_db" => RailsMultisite::ConnectionManagement.current_db,
          },
        }
        job_params[:queue] = config_value("queue_arn") if config_value("queue_arn").present?

        response = mediaconvert_client.create_job(job_params)
        asset.update!(external_job_id: response.job.id, state: :processing)
        asset.publish_status_update!
        true
      rescue Aws::MediaConvert::Errors::ServiceError => e
        asset.update!(state: :failed, error_code: e.code.to_s, error_message: e.message)
        asset.publish_status_update!
        false
      end

      def poll_status(asset)
        return { state: :failed, error_code: "missing_job_id" } if asset.external_job_id.blank?

        response = mediaconvert_client.get_job(id: asset.external_job_id)
        job = response.job

        case job.status
        when "COMPLETE"
          if finalize_completed_asset!(asset, job_details: extract_job_details(job)) == :rejected
            { state: :failed, error_code: "duration_exceeded", error_message: asset.error_message }
          else
            { state: :ready, progress_percent: 100 }
          end
        when "ERROR", "CANCELED"
          {
            state: :failed,
            error_code: job.error_code.to_s.presence || "mediaconvert_error",
            error_message: job.error_message,
          }
        when "SUBMITTED", "PROGRESSING"
          { state: :processing, progress_percent: job.job_percent_complete.to_i.clamp(0, 99) }
        else
          { state: :failed, error_code: "unexpected_status", error_message: job.status.to_s }
        end
      end

      def handle_webhook(request:)
        verify_eventbridge_secret!(request)

        payload = JSON.parse(request.raw_post)
        detail = payload["detail"] || payload
        user_metadata = detail["userMetadata"] || detail["user_metadata"] || {}
        token = user_metadata["discourse_video_token"]
        job_id = detail["jobId"] || detail["job_id"]

        asset = find_webhook_asset(token: token, external_job_id: job_id)
        return { handled: false, reason: "asset_not_found" } if asset.nil?

        status = (detail["status"] || "").upcase
        case status
        when "COMPLETE"
          # Finishing a video fetches job details and imports the captured poster.
          if !asset.state_ready?
            Jobs.enqueue(:poll_video_asset_status, video_asset_id: asset.id, attempt: 0)
          end
          { handled: true, asset_token: asset.token, state: asset.state }
        when "PROGRESSING", "STATUS_UPDATE"
          record_progress!(asset, progress_percent: detail.dig("jobProgress", "jobPercentComplete"))
          { handled: true, asset_token: asset.token, state: asset.state }
        when "ERROR", "CANCELED"
          return { handled: false, reason: "already_ready" } if asset.state_ready?

          asset.update!(
            state: :failed,
            error_code: detail["errorCode"].to_s.presence || "mediaconvert_error",
            error_message: detail["errorMessage"].to_s,
          )
          asset.publish_status_update!
          { handled: true, asset_token: asset.token, state: "failed" }
        else
          { handled: false, reason: "ignored_status" }
        end
      end

      def cancel(asset)
        return true if asset.external_job_id.blank?
        mediaconvert_client.cancel_job(id: asset.external_job_id)
        true
      rescue Aws::MediaConvert::Errors::ServiceError
        false
      end

      def test_connection
        return { ok: false, message: "role_arn is required" } if role_arn.blank?
        return { ok: false, message: "S3 uploads must be enabled" } unless Discourse.store.external?

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        endpoint_url = discover_or_get_endpoint
        create_client(endpoint: endpoint_url).list_jobs(max_results: 1)
        latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
        {
          ok: endpoint_url.present?,
          endpoint: endpoint_url,
          latency_ms: latency_ms,
          message: "Connected to AWS MediaConvert (#{latency_ms}ms)",
        }
      rescue => e
        { ok: false, message: e.message }
      end

      def build_job_settings(
        input_s3_uri:,
        storage_prefix:,
        asset:,
        source_height: nil,
        source_width: nil
      )
        bucket = s3_bucket_name
        destination_base = "s3://#{bucket}/#{full_s3_prefix(storage_prefix)}"

        cmaf_outputs =
          ladder_heights_within(source_height).map do |height|
            profile = LADDER_PROFILES[height] || LADDER_PROFILES[1080]
            {
              name_modifier: "_#{height}p",
              container_settings: {
                container: "CMFC",
              },
              video_description: {
                height: height,
                scaling_behavior: "DEFAULT",
                respond_to_afd: "NONE",
                anti_alias: "ENABLED",
                color_metadata: "INSERT",
                video_preprocessors: {
                  color_corrector: {
                    color_space_conversion: "FORCE_709",
                  },
                },
                codec_settings: {
                  codec: "H_264",
                  h264_settings: {
                    rate_control_mode: "QVBR",
                    max_bitrate: profile[:max_bitrate],
                    qvbr_settings: {
                      qvbr_quality_level: profile[:qvbr_quality],
                    },
                    codec_profile: height >= 720 ? "HIGH" : "MAIN",
                    scene_change_detect: "TRANSITION_DETECTION",
                    gop_size: 2.0,
                    gop_size_units: "SECONDS",
                    par_control: "INITIALIZE_FROM_SOURCE",
                  },
                },
              },
            }
          end

        # Shared CMAF audio rendition (gracefully omitted if silent input via default_selection)
        cmaf_outputs << {
          name_modifier: "_audio",
          container_settings: {
            container: "CMFC",
          },
          audio_descriptions: [
            {
              audio_source_name: "Audio Selector 1",
              codec_settings: {
                codec: "AAC",
                aac_settings: {
                  bitrate: 128_000,
                  sample_rate: 48_000,
                  coding_mode: "CODING_MODE_2_0",
                },
              },
            },
          ],
        }

        cmaf_group_settings = {
          destination: "#{destination_base}/hls/master",
          destination_settings: s3_destination_settings,
          segment_length: 4,
          fragment_length: 2,
          min_buffer_time: 15,
          segment_control: "SEGMENTED_FILES",
          write_hls_manifest: "ENABLED",
          write_dash_manifest:
            (
              if ActiveModel::Type::Boolean.new.cast(config_value("dash_enabled", false))
                "ENABLED"
              else
                "DISABLED"
              end
            ),
          manifest_compression: "NONE",
          codec_specification: "RFC_4281",
        }.compact

        output_groups = [
          {
            name: LADDER_GROUP_NAME,
            output_group_settings: {
              type: "CMAF_GROUP_SETTINGS",
              cmaf_group_settings: cmaf_group_settings,
            },
            outputs: cmaf_outputs,
          },
          {
            name: "Poster",
            output_group_settings: {
              type: "FILE_GROUP_SETTINGS",
              file_group_settings: {
                destination: "#{destination_base}/poster/frame",
                destination_settings: s3_destination_settings,
              }.compact,
            },
            outputs: [
              {
                name_modifier: "_poster",
                container_settings: {
                  container: "RAW",
                },
                video_description: {
                  width: size_within(1280, source_width),
                  scaling_behavior: "DEFAULT",
                  codec_settings: {
                    codec: "FRAME_CAPTURE",
                    frame_capture_settings: {
                      framerate_numerator: 1,
                      framerate_denominator: 5,
                      max_captures: 3,
                      quality: 82,
                    },
                  },
                }.compact,
              },
            ],
          },
        ]

        if ActiveModel::Type::Boolean.new.cast(config_value("fallback_mp4_enabled", true))
          output_groups << {
            name: "FallbackMP4",
            output_group_settings: {
              type: "FILE_GROUP_SETTINGS",
              file_group_settings: {
                destination: "#{destination_base}/fallback/video",
                destination_settings: s3_destination_settings,
              }.compact,
            },
            outputs: [
              {
                name_modifier: "_720p",
                container_settings: {
                  container: "MP4",
                  mp_4_settings: {
                    moov_placement: "PROGRESSIVE_DOWNLOAD",
                  },
                },
                video_description: {
                  height:
                    size_within(
                      [720, config_value("max_height", DEFAULT_MAX_HEIGHT).to_i].min,
                      source_height,
                    ),
                  scaling_behavior: "DEFAULT",
                  video_preprocessors: {
                    color_corrector: {
                      color_space_conversion: "FORCE_709",
                    },
                  },
                  codec_settings: {
                    codec: "H_264",
                    h264_settings: {
                      rate_control_mode: "QVBR",
                      max_bitrate: 2_800_000,
                      qvbr_settings: {
                        qvbr_quality_level: 7,
                      },
                    },
                  },
                }.compact,
                audio_descriptions: [
                  {
                    audio_source_name: "Audio Selector 1",
                    codec_settings: {
                      codec: "AAC",
                      aac_settings: {
                        bitrate: 128_000,
                        sample_rate: 48_000,
                        coding_mode: "CODING_MODE_2_0",
                      },
                    },
                  },
                ],
              },
            ],
          }
        end

        {
          timecode_config: {
            source: "ZEROBASED",
          },
          output_groups: output_groups,
          inputs: [
            {
              file_input: input_s3_uri,
              audio_selectors: {
                "Audio Selector 1": {
                  default_selection: "DEFAULT",
                },
              },
              video_selector: {
                rotate: "AUTO",
                color_space: "FOLLOW",
              },
            },
          ],
        }
      end

      private

      def finalize_completed_asset!(asset, job_details:)
        # Polling and the webhook both report completion.
        return if asset.state_ready?
        return :rejected if reject_overlong!(asset, job_details[:duration_ms] || asset.duration_ms)

        manifest_rel = "hls/master.m3u8"
        dash_rel =
          (
            if ActiveModel::Type::Boolean.new.cast(config_value("dash_enabled", false))
              "hls/master.mpd"
            else
              nil
            end
          )
        fallback_rel =
          (
            if ActiveModel::Type::Boolean.new.cast(config_value("fallback_mp4_enabled", true))
              "fallback/video_720p.mp4"
            else
              nil
            end
          )

        if Discourse.store.external? && SiteSetting.s3_enable_access_control_tags
          s3_store = Discourse.store
          s3_store
            .s3_helper
            .list(asset.storage_prefix)
            .each { |obj| s3_store.update_file_access_control(obj.key, false) }
        end

        # MediaConvert outputs frame_poster.0000001.jpg (skip frame 0 black intro when available)
        poster_rel =
          if storage_object_exists?(asset.storage_object_path("poster/frame_poster.0000001.jpg"))
            "poster/frame_poster.0000001.jpg"
          elsif storage_object_exists?(asset.storage_object_path("poster/frame_poster.0000000.jpg"))
            "poster/frame_poster.0000000.jpg"
          end

        attrs = {
          state: :ready,
          progress_percent: 100,
          manifest_path: manifest_rel,
          dash_manifest_path: dash_rel,
          fallback_mp4_path: fallback_rel,
          width: job_details[:width] || asset.width,
          height: job_details[:height] || asset.height,
          duration_ms: job_details[:duration_ms] || asset.duration_ms,
          renditions: job_details[:renditions].presence || default_renditions_summary,
          error_code: nil,
          error_message: nil,
        }

        asset.update!(attrs)
        if asset.claim_completion!
          asset.record_encode_usage!
          import_poster_from_storage(asset, poster_rel) if poster_rel.present?
        end
        asset.publish_status_update!
      end

      def extract_job_details(job)
        groups = job.settings&.output_groups.to_a.zip(job.output_group_details.to_a)
        outputs =
          groups.flat_map do |group, details|
            group&.name == LADDER_GROUP_NAME ? details&.output_details.to_a : []
          end

        ladder_details(
          outputs.map do |output|
            {
              duration_ms: output.duration_in_ms,
              width: output.video_details&.width_in_px,
              height: output.video_details&.height_in_px,
            }
          end,
        )
      end

      # Only the outputs a player picks between: the poster and the single-file copy are
      # outputs of the job as well, at sizes of their own.
      def ladder_details(outputs)
        renditions =
          outputs
            .select { |output| output[:height].to_i > 0 }
            .map { |output| { width: output[:width], height: output[:height], codec: "h264" } }
            .uniq { |rendition| rendition[:height] }
        tallest = renditions.max_by { |rendition| rendition[:height] }

        {
          duration_ms: outputs.filter_map { |output| output[:duration_ms] }.first,
          width: tallest&.dig(:width),
          height: tallest&.dig(:height),
          renditions:,
        }
      end

      def default_renditions_summary
        configured_ladder_heights.map { |h| { height: h, codec: "h264" } }
      end

      def verify_eventbridge_secret!(request)
        secret = require_webhook_secret!

        provided = request.headers["X-Discourse-Video-Webhook-Secret"].to_s
        unless ActiveSupport::SecurityUtils.secure_compare(secret, provided)
          raise Discourse::InvalidAccess.new("Invalid MediaConvert webhook secret")
        end
      end

      def s3_destination_settings
        return nil if !SiteSetting.s3_use_acls

        { s3_settings: { access_control: { canned_acl: "PUBLIC_READ" } } }
      end

      def role_arn
        config_value("role_arn").presence || SiteSetting.mediaconvert_role_arn
      end

      def s3_settings_source
        GlobalSetting.use_s3? ? GlobalSetting : SiteSetting
      end

      def aws_region
        config_value("region").presence || s3_settings_source.s3_region
      end

      def s3_bucket_name
        bucket_name, _folder =
          S3Helper.get_bucket_and_folder_path(SiteSetting.Upload.s3_upload_bucket)
        bucket_name
      end

      def full_s3_prefix(storage_prefix)
        _bucket, folder = S3Helper.get_bucket_and_folder_path(SiteSetting.Upload.s3_upload_bucket)
        folder.present? ? File.join(folder, storage_prefix) : storage_prefix
      end

      def build_input_s3_uri(upload)
        key = upload.url.delete_prefix("#{Discourse.store.absolute_base_url}/")
        "s3://#{s3_bucket_name}/#{key}"
      end

      # An output is scaled to its height whatever the source's is, so a rendition taller
      # than the source would only be an enlarged copy of it.
      def ladder_heights_within(source_height)
        heights = configured_ladder_heights
        return heights if source_height.to_i <= 0

        heights.select { |height| height <= source_height }.presence || heights.first(1)
      end

      # An output with no size of its own keeps the source's, so one is only given to make
      # it smaller.
      def size_within(limit, source_size)
        limit if source_size.to_i <= 0 || source_size > limit
      end

      def probe_source(input_s3_uri)
        mediaconvert_client
          .probe(input_files: [{ file_url: input_s3_uri }])
          .probe_results
          &.first
          &.container
      rescue Aws::Errors::ServiceError
        nil
      end

      def mediaconvert_client
        @mediaconvert_client ||= create_client(endpoint: discover_or_get_endpoint)
      end

      def discover_or_get_endpoint
        endpoint = config_value("endpoint").presence || SiteSetting.mediaconvert_endpoint.presence
        if endpoint.present?
          validate_endpoint!(endpoint)
        else
          resp = create_client.describe_endpoints
          endpoint = resp.endpoints&.first&.url
          if endpoint.present?
            validate_endpoint!(endpoint)
            provider.update_column(:config, provider.config.merge("endpoint" => endpoint))
          end
        end
        raise StandardError, "Could not discover AWS MediaConvert endpoint" if endpoint.blank?
        endpoint
      end

      def create_client(endpoint: nil)
        region = aws_region
        validate_region!(region)
        validate_endpoint!(endpoint) if endpoint.present?

        opts = { region: region }
        opts[:endpoint] = endpoint if endpoint.present?

        if credential_value("access_key_id").present? &&
             credential_value("secret_access_key").present?
          opts[:credentials] = Aws::Credentials.new(
            credential_value("access_key_id"),
            credential_value("secret_access_key"),
          )
        else
          creds = S3Helper.s3_credentials(s3_settings_source)
          opts[:credentials] = creds if creds
        end

        Aws::MediaConvert::Client.new(opts)
      end

      def validate_region!(region)
        if region.blank? || !region.to_s.match?(VALID_REGION_REGEX)
          raise Discourse::InvalidParameters.new("Invalid AWS MediaConvert region")
        end
      end

      def validate_endpoint!(url)
        uri = URI.parse(url.to_s)
        if uri.scheme != "https" || uri.userinfo.present? ||
             !uri.host&.match?(VALID_ENDPOINT_HOST_REGEX) || !FinalDestination.new(url).validate_uri
          raise Discourse::InvalidParameters.new("Invalid AWS MediaConvert endpoint")
        end
      rescue URI::InvalidURIError
        raise Discourse::InvalidParameters.new("Invalid AWS MediaConvert endpoint")
      end
    end
  end
end
