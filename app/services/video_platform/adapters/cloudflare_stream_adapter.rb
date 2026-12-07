# frozen_string_literal: true

require "base64"

module VideoPlatform
  module Adapters
    class CloudflareStreamAdapter < BaseAdapter
      ADAPTER_NAME = "cloudflare_stream"
      API_BASE = "https://api.cloudflare.com/client/v4"
      # The provider wants every part but the last to be a multiple of 256 KiB between 5 and 200 MiB.
      TUS_CHUNK_SIZE = 50.megabytes

      def self.storage_mode
        :provider_managed
      end

      def self.capabilities
        {
          hls_cmaf: true,
          dash: true,
          progressive_mp4: false,
          storyboard: false,
          auto_captions: true,
          hdr_tonemap: true,
          av1: false,
          direct_upload: true,
          backup_export: true,
          webhooks: true,
        }
      end

      def self.config_schema
        [
          { key: "account_id", type: "string", required: true },
          { key: "customer_subdomain", type: "string", required: true },
          { key: "signing_key_id", type: "string", required: false },
          { key: "max_duration_seconds", type: "integer", default: 3600 },
        ]
      end

      def self.credential_fields
        [
          { key: "api_token", required: true, secret: true },
          { key: "signing_key_pem", required: false, secret: true },
          { key: "webhook_secret", required: false, secret: true },
        ]
      end

      # The browser opens a resumable upload through this site, which is when the provider
      # first hears of the video. Its one-request uploads stop at 200 MB.
      def create_direct_upload(upload:, asset:, options: {})
        asset.update!(state: :pending_upload, started_at: Time.zone.now)

        {
          upload_strategy: "tus",
          upload_url: "#{Discourse.base_url}/videos/direct-uploads/#{asset.token}/tus",
          headers: {
          },
          chunk_size: TUS_CHUNK_SIZE,
        }
      end

      def open_resumable_upload(asset)
        upload = asset.upload
        resp =
          http_request(
            method: :post,
            url: "#{API_BASE}/accounts/#{account_id}/stream?direct_user=true",
            headers: {
              "Authorization" => "Bearer #{api_token}",
              "Tus-Resumable" => "1.0.0",
              "Upload-Length" => upload.filesize.to_s,
              "Upload-Metadata" => tus_metadata(upload),
            },
            body: "",
          )
        uid = resp["stream-media-id"]
        upload_url = resp["Location"]
        if !resp.is_a?(Net::HTTPSuccess) || uid.blank? || upload_url.blank?
          raise StandardError, "Cloudflare Stream API error: HTTP #{resp.code}"
        end

        asset.update!(external_upload_id: uid, external_asset_id: uid, external_playback_id: uid)
        upload_url
      end

      # Server-to-server copy ingest (used for migration or Discourse-stored source -> CF Stream)
      def submit(asset)
        source_url =
          if Discourse.store.external?
            signed_upload_url(asset.upload, expires_in: 2.hours.to_i)
          else
            UrlHelper.absolute(asset.upload.url)
          end

        body = {
          url: source_url,
          requireSignedURLs: asset.upload.secure?,
          meta: {
            discourse_video_token: asset.token,
            discourse_upload_id: asset.upload_id.to_s,
            name: asset.upload.original_filename,
          },
        }

        resp =
          api_request(
            method: :post,
            path: "/accounts/#{account_id}/stream/copy",
            body: body.to_json,
          )
        parsed = parse_cf_response!(resp)
        uid = parsed.dig("result", "uid")

        asset.update!(
          external_asset_id: uid,
          external_playback_id: uid,
          external_job_id: uid,
          state: :processing,
          started_at: Time.zone.now,
        )
        asset.publish_status_update!
        true
      rescue TemporaryFailure
        raise
      rescue => e
        asset.update!(state: :failed, error_code: "cf_stream_error", error_message: e.message)
        asset.publish_status_update!
        false
      end

      def handle_webhook(request:)
        verify_webhook_signature!(request)

        payload = JSON.parse(request.raw_post)
        uid = payload["uid"]
        token = payload.dig("meta", "discourse_video_token")

        asset = find_webhook_asset(token: token, external_asset_id: uid)
        return { handled: false, reason: "asset_not_found" } if asset.nil?

        apply_cf_video_payload!(asset, payload)
        { handled: true, asset_token: asset.token, state: asset.state }
      end

      def poll_status(asset)
        uid = asset.external_asset_id || asset.external_upload_id
        return { state: :failed, error_code: "missing_uid" } if uid.blank?

        resp = api_request(method: :get, path: "/accounts/#{account_id}/stream/#{uid}")
        parsed = parse_cf_response!(resp)
        result = parsed["result"] || {}
        apply_cf_video_payload!(asset, result)
        if asset.state_failed?
          return(
            { state: :failed, error_code: asset.error_code, error_message: asset.error_message }
          )
        end

        { state: asset.state.to_sym, progress_percent: asset.progress_percent }
      end

      def delete_remote(storage_prefix:, external_asset_id:, external_upload_id: nil)
        uid = external_asset_id || external_upload_id
        return true if uid.blank?
        resp = api_request(method: :delete, path: "/accounts/#{account_id}/stream/#{uid}")
        resp.is_a?(Net::HTTPSuccess) || resp.code.to_i == 404
      end

      def fetch_backup_source_url(asset)
        uid = asset.external_asset_id
        return nil if uid.blank?

        downloads_path = "/accounts/#{account_id}/stream/#{uid}/downloads"
        api_request(method: :post, path: downloads_path, body: "{}")
        download =
          parse_cf_response!(api_request(method: :get, path: downloads_path)).dig(
            "result",
            "default",
          )
        return nil if download&.dig("status") != "ready"
        return download["url"] if !asset.secure?

        token = issue_signed_playback_token(uid, expires_in: 1.hour.to_i, downloadable: true)
        "https://#{customer_subdomain}/#{token}/downloads/default.mp4"
      end

      def protects_playback?
        config_value("signing_key_id").present? && credential_value("signing_key_pem").present?
      end

      def sync_security(asset, secure:)
        uid = asset.external_asset_id
        return true if uid.blank?
        resp =
          api_request(
            method: :post,
            path: "/accounts/#{account_id}/stream/#{uid}",
            body: { requireSignedURLs: secure }.to_json,
          )
        resp.is_a?(Net::HTTPSuccess)
      end

      def public_manifest_url(asset)
        uid = asset.external_playback_id || asset.external_asset_id
        return nil if uid.blank? || customer_subdomain.blank?
        "https://#{customer_subdomain}/#{uid}/manifest/video.m3u8"
      end

      def playback_descriptor(asset, guardian:, expires_in: DEFAULT_PLAYBACK_TTL)
        expires_at = Time.zone.now + expires_in.seconds
        uid = asset.external_playback_id || asset.external_asset_id

        if !asset.secure?
          return(
            {
              token: asset.token,
              state: asset.state,
              auth_mode: "public",
              manifest_url: public_manifest_url(asset),
              dash_manifest_url: "https://#{customer_subdomain}/#{uid}/manifest/video.mpd",
              fallback_mp4_url: nil,
              poster_url:
                asset.public_poster_url ||
                  "https://#{customer_subdomain}/#{uid}/thumbnails/thumbnail.jpg",
              storyboard_url: nil,
              tracks: serialize_tracks(asset, playback_token: nil),
              renditions: asset.renditions,
              duration_ms: asset.duration_ms,
              width: asset.width,
              height: asset.height,
              has_audio: asset.has_audio,
              expires_at: expires_at.iso8601,
            }
          )
        end

        signed_jwt = issue_signed_playback_token(uid, expires_in: expires_in)
        {
          token: asset.token,
          state: asset.state,
          auth_mode: "provider_jwt",
          manifest_url: "https://#{customer_subdomain}/#{signed_jwt}/manifest/video.m3u8",
          dash_manifest_url: "https://#{customer_subdomain}/#{signed_jwt}/manifest/video.mpd",
          fallback_mp4_url: nil,
          poster_url:
            signed_poster_url(asset, expires_in: expires_in) ||
              "https://#{customer_subdomain}/#{signed_jwt}/thumbnails/thumbnail.jpg",
          storyboard_url: nil,
          tracks:
            serialize_tracks(
              asset,
              playback_token: issue_playback_token(asset, guardian:, expires_in:),
            ),
          renditions: asset.renditions,
          duration_ms: asset.duration_ms,
          width: asset.width,
          height: asset.height,
          has_audio: asset.has_audio,
          expires_at: expires_at.iso8601,
        }
      end

      def test_connection
        if account_id.blank? || api_token.blank?
          return { ok: false, message: "account_id and api_token are required" }
        end

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        resp =
          api_request(method: :get, path: "/accounts/#{account_id}/stream?limit=1", timeout: 10)
        latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

        if resp.is_a?(Net::HTTPSuccess)
          {
            ok: true,
            latency_ms: latency_ms,
            message: "Connected to Cloudflare Stream (#{latency_ms}ms)",
          }
        else
          {
            ok: false,
            latency_ms: latency_ms,
            message: "Cloudflare Stream returned HTTP #{resp.code}",
          }
        end
      rescue => e
        { ok: false, message: e.message }
      end

      private

      def account_id
        config_value("account_id").to_s
      end

      def customer_subdomain
        config_value("customer_subdomain").to_s.sub(%r{\Ahttps?://}, "").chomp("/")
      end

      def api_token
        credential_value("api_token").to_s
      end

      def api_request(method:, path:, body: nil, timeout: DEFAULT_HTTP_TIMEOUT)
        http_request(
          method: method,
          url: "#{API_BASE}#{path}",
          headers: {
            "Authorization" => "Bearer #{api_token}",
            "Content-Type" => "application/json",
          },
          body: body,
          timeout: timeout,
        )
      end

      def tus_metadata(upload)
        max_duration = [
          config_value("max_duration_seconds", SiteSetting.video_max_duration_seconds).to_i,
          SiteSetting.video_max_duration_seconds,
        ].min

        metadata = [
          "name #{Base64.strict_encode64(upload.original_filename)}",
          "maxDurationSeconds #{Base64.strict_encode64(max_duration.to_s)}",
        ]
        metadata << "requiresignedurls" if upload.secure?
        metadata.join(",")
      end

      def parse_cf_response!(resp)
        raise_if_busy!(resp)

        parsed = JSON.parse(resp.body)
        if !resp.is_a?(Net::HTTPSuccess) || parsed["success"] == false
          err_msg =
            parsed["errors"]&.map { |e| e["message"] }&.join(", ").presence || "HTTP #{resp.code}"
          raise StandardError, "Cloudflare Stream API error: #{err_msg}"
        end
        parsed
      end

      def verify_webhook_signature!(request)
        secret = require_webhook_secret!

        header = request.headers["Webhook-Signature"].to_s
        parts =
          header
            .split(",")
            .each_with_object({}) do |pair, acc|
              k, v = pair.split("=", 2)
              acc[k.strip] = v.strip if k && v
            end

        valid =
          VideoPlatform::HmacSigner.verify_request?(
            secret: secret,
            timestamp: parts["time"],
            payload: request.raw_post,
            signature: parts["sig1"],
          )
        unless valid
          raise Discourse::InvalidAccess.new("Invalid Cloudflare Stream webhook signature")
        end
      end

      def issue_signed_playback_token(uid, expires_in:, downloadable: false)
        key_id = config_value("signing_key_id")
        pem = credential_value("signing_key_pem")
        if key_id.blank? || pem.blank?
          raise Discourse::InvalidParameters.new(
                  "Cloudflare Stream signing_key_id and signing_key_pem are required for secure uploads",
                )
        end

        payload = {
          sub: uid,
          kid: key_id,
          exp: Time.now.to_i + expires_in.to_i,
          accessRules: [{ type: "any", action: "allow" }],
        }
        payload[:downloadable] = true if downloadable

        VideoPlatform::HmacSigner.issue_rs256_jwt(
          header: {
            kid: key_id,
          },
          payload: payload,
          # The API hands the key out base64-encoded.
          private_key_pem: pem.include?("BEGIN") ? pem : Base64.decode64(pem),
        )
      end

      def apply_cf_video_payload!(asset, data)
        status_obj = data["status"] || {}
        state_str = status_obj["state"].to_s
        ready_to_stream = data["readyToStream"] == true || state_str == "ready"

        if data.key?("requireSignedURLs") && data["requireSignedURLs"] != asset.secure?
          Jobs.enqueue(:sync_video_asset_security, video_asset_id: asset.id)
        end

        if ready_to_stream
          # A video whose length is not known yet is given a negative one.
          duration_ms =
            data["duration"].to_f > 0 ? (data["duration"].to_f * 1000).round : asset.duration_ms
          # Only an upload from a browser is held to a length by the provider itself.
          return if reject_overlong!(asset, duration_ms)

          was_ready = asset.state_ready?
          asset.update!(
            state: :ready,
            progress_percent: 100,
            external_asset_id: data["uid"].presence || asset.external_asset_id,
            external_playback_id: data["uid"].presence || asset.external_playback_id,
            duration_ms: duration_ms,
            width: data.dig("input", "width") || asset.width,
            height: data.dig("input", "height") || asset.height,
            manifest_path: data.dig("playback", "hls").presence || public_manifest_url(asset),
            dash_manifest_path: data.dig("playback", "dash"),
            completed_at: asset.completed_at || Time.zone.now,
            error_code: nil,
            error_message: nil,
          )
          if !was_ready
            thumb_url = data["thumbnail"]
            import_poster_from_url(asset, thumb_url) if thumb_url.present? && !asset.secure?
            asset.record_encode_usage!
            if provider.backup_to_store? && asset.source_backed_up_at.nil?
              Jobs.enqueue(:backup_video_source, video_asset_id: asset.id)
            end
          end
          asset.publish_status_update!
        elsif state_str == "error"
          asset.update!(
            state: :failed,
            error_code: status_obj["errorReasonCode"].presence || "cf_stream_error",
            error_message: status_obj["errorReasonText"],
          )
          asset.publish_status_update!
        else
          record_progress!(asset, progress_percent: status_obj["pctComplete"])
        end
      end
    end
  end
end
