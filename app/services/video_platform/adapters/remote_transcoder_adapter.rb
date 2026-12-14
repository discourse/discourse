# frozen_string_literal: true

module VideoPlatform
  module Adapters
    # Hands transcoding to a remote worker over HTTP. The worker never holds storage
    # credentials: it asks for presigned upload URLs for the files it produces.
    class RemoteTranscoderAdapter < BaseAdapter
      ADAPTER_NAME = "remote_transcoder"
      PROTOCOL_VERSION = "v1"
      CALLBACK_TOKEN_TTL = 4.hours.to_i
      PRESIGN_PUT_TTL = 1.hour.to_i
      # Outputs land on the uploads origin, so a worker must not be able to place markup there.
      OUTPUT_CONTENT_TYPES = {
        ".m3u8" => "application/vnd.apple.mpegurl",
        ".mpd" => "application/dash+xml",
        ".m4s" => "video/iso.segment",
        ".mp4" => "video/mp4",
        ".m4a" => "audio/mp4",
        ".vtt" => "text/vtt; charset=utf-8",
        ".jpg" => "image/jpeg",
        ".jpeg" => "image/jpeg",
        ".webp" => "image/webp",
        ".png" => "image/png",
      }.freeze

      def self.storage_mode
        :discourse_store
      end

      def self.capabilities
        {
          hls_cmaf: true,
          dash: true,
          progressive_mp4: true,
          storyboard: true,
          auto_captions: false,
          hdr_tonemap: true,
          av1: true,
          direct_upload: false,
          backup_export: false,
          webhooks: false,
        }
      end

      def self.config_schema
        [
          { key: "worker_url", type: "url", required: true },
          { key: "callback_base_url", type: "url", required: false },
          { key: "max_height", type: "integer", default: DEFAULT_MAX_HEIGHT },
          { key: "crf", type: "integer", default: 23 },
          { key: "video_codecs", type: "array", default: ["h264"] },
          { key: "fallback_mp4_enabled", type: "boolean", default: true },
          { key: "storyboard_enabled", type: "boolean", default: true },
        ]
      end

      def self.credential_fields
        [{ key: "shared_secret", required: true, secret: true }]
      end

      def submit(asset)
        worker_url = normalized_worker_url
        if worker_url.blank?
          raise Discourse::InvalidParameters.new("Remote transcoder worker_url is required")
        end
        if shared_secret.blank?
          raise Discourse::InvalidParameters.new("Remote transcoder shared_secret is required")
        end

        prefix = asset.storage_prefix.presence || storage_prefix_for(asset)
        asset.update!(storage_prefix: prefix, state: :queued, started_at: Time.zone.now)

        callback_token = issue_callback_token(asset)
        payload = build_job_payload(asset, callback_token: callback_token)
        body = payload.to_json

        resp = signed_worker_request(method: :post, path: "/v1/jobs", body: body)
        raise_if_busy!(resp)

        unless resp.is_a?(Net::HTTPSuccess)
          error_msg =
            "Remote transcoder rejected job (HTTP #{resp.code}): #{resp.body.to_s.truncate(500)}"
          asset.update!(state: :failed, error_code: "worker_rejected", error_message: error_msg)
          asset.publish_status_update!
          return false
        end

        parsed =
          begin
            JSON.parse(resp.body)
          rescue StandardError
            {}
          end
        asset.update!(external_job_id: parsed["job_id"].presence || asset.token, state: :queued)
        asset.publish_status_update!
        true
      end

      def poll_status(asset)
        return { state: :failed, error_code: "missing_job_id" } if asset.external_job_id.blank?

        resp =
          signed_worker_request(method: :get, path: "/v1/jobs/#{CGI.escape(asset.external_job_id)}")
        return { state: :processing } unless resp.is_a?(Net::HTTPSuccess)

        data = JSON.parse(resp.body)
        case data["state"]
        when "ready", "complete"
          # Only the completion callback knows where the outputs are; without it there is nothing to play.
          asset.manifest_path.present? ? { state: :ready } : { state: :processing }
        when "failed", "error"
          {
            state: :failed,
            error_code: data["error_code"] || "transcode_failed",
            error_message: data["error_message"],
          }
        when "probing"
          { state: :probing, progress_percent: data["progress_percent"].to_i }
        else
          { state: :processing, progress_percent: data["progress_percent"].to_i }
        end
      rescue => e
        Rails.logger.warn(
          "RemoteTranscoderAdapter#poll_status failed for asset #{asset.id}: #{e.message}",
        )
        { state: :processing }
      end

      def cancel(asset)
        return true if asset.external_job_id.blank?
        resp =
          signed_worker_request(
            method: :delete,
            path: "/v1/jobs/#{CGI.escape(asset.external_job_id)}",
          )
        resp.is_a?(Net::HTTPSuccess) || resp.code.to_i == 404
      rescue => e
        Rails.logger.warn(
          "RemoteTranscoderAdapter#cancel failed for asset #{asset.id}: #{e.message}",
        )
        false
      end

      def test_connection
        worker_url = normalized_worker_url
        return { ok: false, message: "worker_url is required" } if worker_url.blank?
        return { ok: false, message: "shared_secret is required" } if shared_secret.blank?

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        resp = signed_worker_request(method: :get, path: "/v1/health", timeout: 10)
        latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

        if resp.is_a?(Net::HTTPSuccess)
          data =
            begin
              JSON.parse(resp.body)
            rescue StandardError
              {}
            end
          {
            ok: true,
            latency_ms: latency_ms,
            protocol_version: data["protocol_version"] || PROTOCOL_VERSION,
            encoders: data["encoders"] || [],
            queue_depth: data["queue_depth"],
            message: "Connected to remote transcoder (#{latency_ms}ms)",
          }
        else
          {
            ok: false,
            latency_ms: latency_ms,
            message: "Worker health check failed with HTTP #{resp.code}",
          }
        end
      rescue => e
        { ok: false, message: e.message }
      end

      # Generates batch presigned PUT URLs (S3) or signed Discourse local upload URLs (LocalStore)
      # so the remote worker never needs bucket credentials.
      def presign_outputs(asset, files:, callback_token:)
        if asset.storage_prefix.blank?
          raise Discourse::InvalidParameters.new("storage_prefix missing")
        end

        files.map do |file_spec|
          rel_path = sanitize_relative_output_path(file_spec["path"] || file_spec[:path])
          raise Discourse::InvalidParameters.new("Invalid output path") if rel_path.blank?

          content_type = OUTPUT_CONTENT_TYPES.fetch(File.extname(rel_path).downcase)
          full_key = File.join(asset.storage_prefix, rel_path)
          cache_control = cache_control_for(rel_path)

          if Discourse.store.external?
            s3_store = Discourse.store
            opts =
              s3_store.default_s3_options(secure: false).merge(
                content_type: content_type,
                cache_control: cache_control,
              )
            s3_key = s3_store.s3_helper.object(full_key).key
            url, headers =
              s3_store.s3_helper.presigned_request(
                s3_key,
                method: :put_object,
                expires_in: PRESIGN_PUT_TTL,
                opts: opts,
              )
            # The signature covers the content type, which the signer leaves out of the headers
            # it hands back, as it does the cache lifetime.
            headers =
              headers.merge("Content-Type" => content_type, "Cache-Control" => cache_control)
            { path: rel_path, method: "PUT", url: url, headers: headers }
          else
            local_url =
              "#{callback_base_url}/videos/transcoder/jobs/#{asset.token}/upload/#{rel_path}"
            {
              path: rel_path,
              method: "PUT",
              url: local_url,
              headers: {
                "Authorization" => "Bearer #{callback_token}",
                "Content-Type" => content_type,
              },
            }
          end
        end
      end

      def issue_callback_token(asset)
        VideoPlatform::HmacSigner.issue_token(
          payload: {
            scope: "transcoder_callback",
            asset_token: asset.token,
            provider_id: provider.id,
          },
          secret: callback_signing_secret,
          expires_in: CALLBACK_TOKEN_TTL,
        )
      end

      def verify_callback_token(token, asset_token:)
        decoded = VideoPlatform::HmacSigner.verify_token(token, secret: callback_signing_secret)
        return nil if decoded.nil?
        return nil unless decoded["scope"] == "transcoder_callback"
        return nil unless decoded["asset_token"] == asset_token
        return nil unless decoded["provider_id"].to_i == provider.id
        decoded
      end

      def sanitize_relative_output_path(path)
        return nil if path.blank?
        str = path.to_s.strip
        return nil if str.start_with?("/", "~") || str.include?("\\") || str.include?("\0")

        parts = str.split("/")
        return nil if parts.empty? || parts.any? { |p| p.empty? || p == "." || p == ".." }
        return nil if !OUTPUT_CONTENT_TYPES.key?(File.extname(parts.last).downcase)
        parts.join("/")
      end

      private

      def normalized_worker_url
        config_value("worker_url").to_s.chomp("/")
      end

      def callback_base_url
        config_value("callback_base_url").presence&.to_s&.chomp("/") || Discourse.base_url
      end

      def shared_secret
        credential_value("shared_secret").to_s
      end

      def callback_signing_secret
        "#{VideoPlatform::HmacSigner.callback_secret}:#{provider.id}:#{shared_secret}"
      end

      def signed_worker_request(method:, path:, body: nil, timeout: DEFAULT_HTTP_TIMEOUT)
        timestamp = Time.now.to_i.to_s
        headers = {
          "Content-Type" => "application/json",
          "Accept" => "application/json",
          "X-Discourse-Video-Timestamp" => timestamp,
          "X-Discourse-Video-Protocol" => PROTOCOL_VERSION,
        }

        url = "#{normalized_worker_url}#{path}"
        # Method and path are signed with the body so one captured request cannot authorize another.
        headers["X-Discourse-Video-Signature"] = VideoPlatform::HmacSigner.sign_request(
          secret: shared_secret,
          timestamp: timestamp,
          payload: "#{method.to_s.upcase}\n#{URI.parse(url).path}\n#{body}",
        )

        # A self-hosted worker usually listens on a port that URL validation rejects. The
        # connection is still IP-filtered, so an internal worker has to be listed in
        # `allowed_internal_hosts`.
        http_request(
          method: method,
          url: url,
          headers: headers,
          body: body,
          timeout: timeout,
          validate_uri: false,
        )
      end

      def build_job_payload(asset, callback_token:)
        upload = asset.upload
        {
          job_id: asset.token,
          protocol_version: PROTOCOL_VERSION,
          input: {
            url: build_input_download_url(asset, callback_token: callback_token),
            sha1: upload.sha1,
            filename: upload.original_filename,
            filesize: upload.filesize,
          },
          profile: {
            packaging: "cmaf_hls",
            segment_duration_sec: 4,
            video_codecs: Array(config_value("video_codecs", ["h264"])),
            max_height: config_value("max_height", DEFAULT_MAX_HEIGHT).to_i,
            ladder_heights: configured_ladder_heights,
            rate_control: {
              mode: "crf",
              crf: config_value("crf", 23).to_i,
              maxrate_factor: 1.4,
            },
            hdr_to_sdr: true,
            audio: {
              codec: "aac",
              bitrate_kbps: 128,
              channels: 2,
              normalize_lufs: -16,
            },
            poster: {
              format: "jpg",
              width: 1280,
              skip_black_frames: true,
            },
            storyboard: {
              enabled:
                ActiveModel::Type::Boolean.new.cast(config_value("storyboard_enabled", true)),
              interval_sec: 5,
              thumb_width: 160,
              columns: 5,
            },
            fallback_mp4: {
              enabled:
                ActiveModel::Type::Boolean.new.cast(config_value("fallback_mp4_enabled", true)),
              max_height: 720,
            },
            limits: {
              max_duration_sec: SiteSetting.video_max_duration_seconds,
            },
          },
          callbacks: {
            token: callback_token,
            presign_outputs_url:
              "#{callback_base_url}/videos/transcoder/jobs/#{asset.token}/presign-outputs",
            progress_url: "#{callback_base_url}/videos/transcoder/jobs/#{asset.token}/progress",
            complete_url: "#{callback_base_url}/videos/transcoder/jobs/#{asset.token}/complete",
          },
        }
      end

      def build_input_download_url(asset, callback_token:)
        upload = asset.upload
        if Discourse.store.external?
          signed_upload_url(upload, expires_in: 2.hours.to_i)
        else
          "#{callback_base_url}/videos/transcoder/jobs/#{asset.token}/source?token=#{CGI.escape(callback_token)}"
        end
      end

      def cache_control_for(rel_path)
        if rel_path.end_with?(".m4s", ".mp4", ".jpg", ".jpeg", ".webp", ".png")
          "public, max-age=31536000, immutable"
        else
          "public, max-age=300"
        end
      end
    end
  end
end
