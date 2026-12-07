# frozen_string_literal: true

require "base64"

module VideoPlatform
  module Adapters
    class MuxAdapter < BaseAdapter
      ADAPTER_NAME = "mux"
      API_BASE = "https://api.mux.com"

      def self.storage_mode
        :provider_managed
      end

      def self.capabilities
        {
          hls_cmaf: true,
          dash: false,
          progressive_mp4: true,
          storyboard: true,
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
          {
            key: "video_quality",
            type: "string",
            default: "plus",
            choices: %w[basic plus premium],
          },
          { key: "signing_key_id", type: "string", required: false },
          { key: "cors_origin", type: "string", required: false },
        ]
      end

      def self.credential_fields
        [
          { key: "token_id", required: true, secret: false },
          { key: "token_secret", required: true, secret: true },
          { key: "signing_private_key", required: false, secret: true },
          { key: "webhook_secret", required: false, secret: true },
        ]
      end

      def create_direct_upload(upload:, asset:, options: {})
        body = {
          cors_origin: config_value("cors_origin").presence || Discourse.base_url,
          new_asset_settings: {
            playback_policies: [upload.secure? ? "signed" : "public"],
            video_quality: config_value("video_quality", "plus"),
            master_access: provider.backup_to_store? ? "temporary" : "none",
            passthrough: asset.token,
          },
        }

        resp = api_request(method: :post, path: "/video/v1/uploads", body: body.to_json)
        parsed = parse_mux_response!(resp)
        data = parsed["data"]

        asset.update!(
          external_upload_id: data["id"],
          state: :pending_upload,
          started_at: Time.zone.now,
        )

        {
          upload_strategy: "put",
          upload_url: data["url"],
          headers: {
          },
          external_upload_id: data["id"],
        }
      end

      def submit(asset)
        source_url =
          if Discourse.store.external?
            signed_upload_url(asset.upload, expires_in: 2.hours.to_i)
          else
            UrlHelper.absolute(asset.upload.url)
          end

        body = {
          input: [{ url: source_url }],
          playback_policies: [asset.upload.secure? ? "signed" : "public"],
          video_quality: config_value("video_quality", "plus"),
          passthrough: asset.token,
        }

        resp = api_request(method: :post, path: "/video/v1/assets", body: body.to_json)
        parsed = parse_mux_response!(resp)
        data = parsed["data"]
        playback_id = data.dig("playback_ids", 0, "id")

        asset.update!(
          external_asset_id: data["id"],
          external_playback_id: playback_id,
          state: :processing,
          started_at: Time.zone.now,
        )
        asset.publish_status_update!
        true
      rescue TemporaryFailure
        raise
      rescue => e
        asset.update!(state: :failed, error_code: "mux_error", error_message: e.message)
        asset.publish_status_update!
        false
      end

      def handle_webhook(request:)
        verify_mux_signature!(request)

        payload = JSON.parse(request.raw_post)
        event_type = payload["type"].to_s
        data = payload["data"] || {}
        token = data["passthrough"]

        asset =
          find_webhook_asset(
            token: token,
            external_upload_id: data["upload_id"],
            external_asset_id: data["id"],
          )
        # Upload events identify themselves by the upload id rather than an asset id.
        asset ||= find_webhook_asset(external_upload_id: data["id"]) if event_type.start_with?(
          "video.upload.",
        )
        return { handled: false, reason: "asset_not_found" } if asset.nil?

        case event_type
        when "video.upload.asset_created"
          record_progress!(asset, external_asset_id: data["asset_id"])
        when "video.asset.ready"
          apply_mux_ready!(asset, data)
        when "video.asset.errored", "video.upload.errored"
          messages = Array(data.dig("errors", "messages")).join("; ")
          asset.update!(
            state: :failed,
            error_code: data.dig("errors", "type").presence || "mux_error",
            error_message: messages.presence || event_type,
          )
          asset.publish_status_update!
        else
          return { handled: false, reason: "ignored_event" }
        end

        { handled: true, asset_token: asset.token, state: asset.state }
      end

      def poll_status(asset)
        if asset.external_asset_id.blank? && asset.external_upload_id.present?
          up_resp = api_request(method: :get, path: "/video/v1/uploads/#{asset.external_upload_id}")
          up_data = parse_mux_response!(up_resp)["data"] || {}
          asset.update!(external_asset_id: up_data["asset_id"]) if up_data["asset_id"].present?
        end

        return { state: :processing } if asset.external_asset_id.blank?

        resp = api_request(method: :get, path: "/video/v1/assets/#{asset.external_asset_id}")
        data = parse_mux_response!(resp)["data"] || {}

        case data["status"]
        when "ready"
          apply_mux_ready!(asset, data)
          if asset.state_failed?
            { state: :failed, error_code: asset.error_code, error_message: asset.error_message }
          else
            { state: :ready, progress_percent: 100 }
          end
        when "errored"
          {
            state: :failed,
            error_code: data.dig("errors", "type") || "mux_error",
            error_message: Array(data.dig("errors", "messages")).join("; "),
          }
        else
          { state: :processing, progress_percent: 50 }
        end
      end

      def delete_remote(storage_prefix:, external_asset_id:, external_upload_id: nil)
        external_asset_id = external_asset_id.presence || discard_upload(external_upload_id)
        return true if external_asset_id.blank?
        resp = api_request(method: :delete, path: "/video/v1/assets/#{external_asset_id}")
        resp.is_a?(Net::HTTPSuccess) || resp.code.to_i == 404
      end

      def protects_playback?
        config_value("signing_key_id").present? && credential_value("signing_private_key").present?
      end

      def sync_security(asset, secure:)
        # A video Mux has not made yet gets the right policy once it is ready.
        return true if asset.external_asset_id.blank?

        resp = api_request(method: :get, path: "/video/v1/assets/#{asset.external_asset_id}")
        data = parse_mux_response!(resp)["data"] || {}
        playback_id = playback_id_for(asset, data["playback_ids"])
        return true if playback_id == asset.external_playback_id

        asset.update!(playback_attributes(playback_id))
        asset.publish_status_update! if asset.state_ready?
        true
      end

      def fetch_backup_source_url(asset)
        return nil if asset.external_asset_id.blank?

        # The master is prepared after the request for it, and its URL stays valid for a day.
        api_request(
          method: :put,
          path: "/video/v1/assets/#{asset.external_asset_id}/master-access",
          body: { master_access: "temporary" }.to_json,
        )

        resp = api_request(method: :get, path: "/video/v1/assets/#{asset.external_asset_id}")
        master = parse_mux_response!(resp).dig("data", "master") || {}
        master["url"] if master["status"] == "ready"
      end

      def public_manifest_url(asset)
        pid = asset.external_playback_id
        return nil if pid.blank?
        "https://stream.mux.com/#{pid}.m3u8"
      end

      def public_storyboard_url(asset)
        pid = asset.external_playback_id
        return nil if pid.blank?
        "https://image.mux.com/#{pid}/storyboard.vtt"
      end

      def playback_descriptor(asset, guardian:, expires_in: DEFAULT_PLAYBACK_TTL)
        expires_at = Time.zone.now + expires_in.seconds
        pid = asset.external_playback_id

        if !asset.secure?
          return(
            {
              token: asset.token,
              state: asset.state,
              auth_mode: "public",
              manifest_url: "https://stream.mux.com/#{pid}.m3u8",
              dash_manifest_url: nil,
              fallback_mp4_url: nil,
              poster_url: asset.public_poster_url || "https://image.mux.com/#{pid}/thumbnail.jpg",
              storyboard_url: "https://image.mux.com/#{pid}/storyboard.vtt",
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

        video_jwt = issue_mux_jwt(pid, audience: "v", expires_in: expires_in)
        thumb_jwt = issue_mux_jwt(pid, audience: "t", expires_in: expires_in)
        storyboard_jwt = issue_mux_jwt(pid, audience: "s", expires_in: expires_in)

        {
          token: asset.token,
          state: asset.state,
          auth_mode: "provider_jwt",
          manifest_url: "https://stream.mux.com/#{pid}.m3u8?token=#{video_jwt}",
          dash_manifest_url: nil,
          fallback_mp4_url: nil,
          poster_url:
            signed_poster_url(asset, expires_in: expires_in) ||
              "https://image.mux.com/#{pid}/thumbnail.jpg?token=#{thumb_jwt}",
          storyboard_url: "https://image.mux.com/#{pid}/storyboard.vtt?token=#{storyboard_jwt}",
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
        if credential_value("token_id").blank? || credential_value("token_secret").blank?
          return { ok: false, message: "token_id and token_secret are required" }
        end

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        resp = api_request(method: :get, path: "/video/v1/assets?limit=1", timeout: 10)
        latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

        if resp.is_a?(Net::HTTPSuccess)
          { ok: true, latency_ms: latency_ms, message: "Connected to Mux (#{latency_ms}ms)" }
        else
          { ok: false, latency_ms: latency_ms, message: "Mux API returned HTTP #{resp.code}" }
        end
      rescue => e
        { ok: false, message: e.message }
      end

      private

      def api_request(method:, path:, body: nil, timeout: DEFAULT_HTTP_TIMEOUT)
        basic =
          Base64.strict_encode64(
            "#{credential_value("token_id")}:#{credential_value("token_secret")}",
          )
        http_request(
          method: method,
          url: "#{API_BASE}#{path}",
          headers: {
            "Authorization" => "Basic #{basic}",
            "Content-Type" => "application/json",
          },
          body: body,
          timeout: timeout,
        )
      end

      # An upload still waiting for its file is cancelled, so that no video is made from it.
      # One that already became a video can't be cancelled; that video's id is returned.
      def discard_upload(upload_id)
        return if upload_id.blank?

        cancelled = api_request(method: :put, path: "/video/v1/uploads/#{upload_id}/cancel")
        return if cancelled.is_a?(Net::HTTPSuccess)

        resp = api_request(method: :get, path: "/video/v1/uploads/#{upload_id}")
        return if resp.code.to_i == 404
        # With no answer, a video may have been made from the upload and still be kept.
        raise StandardError, "Mux API error: HTTP #{resp.code}" if !resp.is_a?(Net::HTTPSuccess)

        JSON.parse(resp.body).dig("data", "asset_id")
      end

      # A playback id only answers requests made the way its policy says: signed ones for
      # "signed", unsigned ones for "public". The video is given one for the policy its
      # upload calls for, and loses the others.
      def playback_id_for(asset, playback_ids)
        policy = asset.secure? ? "signed" : "public"
        matching, others = Array(playback_ids).partition { |entry| entry["policy"] == policy }
        playback_ids_path = "/video/v1/assets/#{asset.external_asset_id}/playback-ids"

        playback_id =
          matching.first&.dig("id") ||
            parse_mux_response!(
              api_request(method: :post, path: playback_ids_path, body: { policy: }.to_json),
            ).dig("data", "id")

        (others + matching.drop(1)).each do |entry|
          resp = api_request(method: :delete, path: "#{playback_ids_path}/#{entry["id"]}")
          next if resp.is_a?(Net::HTTPSuccess) || resp.code.to_i == 404

          # A playback id left in place goes on playing the video the way its policy allows.
          raise StandardError, "Mux API error: HTTP #{resp.code}"
        end

        playback_id
      end

      def playback_attributes(playback_id)
        {
          external_playback_id: playback_id,
          manifest_path: "https://stream.mux.com/#{playback_id}.m3u8",
          storyboard_vtt_path: "https://image.mux.com/#{playback_id}/storyboard.vtt",
        }
      end

      def parse_mux_response!(resp)
        raise_if_busy!(resp)

        parsed = JSON.parse(resp.body)
        unless resp.is_a?(Net::HTTPSuccess)
          err = Array(parsed.dig("error", "messages")).join(", ").presence || "HTTP #{resp.code}"
          raise StandardError, "Mux API error: #{err}"
        end
        parsed
      end

      def verify_mux_signature!(request)
        secret = require_webhook_secret!

        header = request.headers["Mux-Signature"].to_s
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
            timestamp: parts["t"],
            payload: request.raw_post,
            signature: parts["v1"],
          )
        raise Discourse::InvalidAccess.new("Invalid Mux webhook signature") unless valid
      end

      def issue_mux_jwt(playback_id, audience:, expires_in:)
        key_id = config_value("signing_key_id")
        pem = credential_value("signing_private_key")
        if key_id.blank? || pem.blank?
          raise Discourse::InvalidParameters.new(
                  "Mux signing_key_id and signing_private_key are required for secure uploads",
                )
        end

        # Mux signing keys are sometimes base64-encoded PEMs
        decoded_pem = pem.include?("BEGIN") ? pem : Base64.decode64(pem)
        VideoPlatform::HmacSigner.issue_rs256_jwt(
          header: {
            kid: key_id,
          },
          payload: {
            sub: playback_id,
            aud: audience,
            exp: Time.now.to_i + expires_in.to_i,
            kid: key_id,
          },
          private_key_pem: decoded_pem,
        )
      end

      def apply_mux_ready!(asset, data)
        was_ready = asset.state_ready?
        asset.external_asset_id = data["id"].presence || asset.external_asset_id
        duration_ms = (data["duration"].to_f * 1000).round if data["duration"].present?
        return if reject_overlong!(asset, duration_ms)

        playback_id = playback_id_for(asset, data["playback_ids"])
        video_track = Array(data["tracks"]).find { |t| t["type"] == "video" } || {}
        audio_track = Array(data["tracks"]).find { |t| t["type"] == "audio" }

        asset.update!(
          state: :ready,
          progress_percent: 100,
          **playback_attributes(playback_id),
          duration_ms: duration_ms || asset.duration_ms,
          width: video_track["max_width"] || asset.width,
          height: video_track["max_height"] || asset.height,
          frame_rate: video_track["max_frame_rate"] || asset.frame_rate,
          has_audio: audio_track.present?,
          completed_at: asset.completed_at || Time.zone.now,
          error_code: nil,
          error_message: nil,
        )

        if !was_ready
          if !asset.secure?
            import_poster_from_url(asset, "https://image.mux.com/#{playback_id}/thumbnail.jpg")
          end
          asset.record_encode_usage!
          if provider.backup_to_store? && asset.source_backed_up_at.nil?
            Jobs.enqueue(:backup_video_source, video_asset_id: asset.id)
          end
        end
        asset.publish_status_update!
      end
    end
  end
end
