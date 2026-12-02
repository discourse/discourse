# frozen_string_literal: true

require "digest"

module VideoPlatform
  module Adapters
    class BunnyStreamAdapter < BaseAdapter
      ADAPTER_NAME = "bunny_stream"
      API_BASE = "https://video.bunnycdn.com"
      TUS_ENDPOINT = "https://video.bunnycdn.com/tusupload"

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
          hdr_tonemap: false,
          av1: false,
          direct_upload: true,
          backup_export: true,
          webhooks: true,
        }
      end

      def self.config_schema
        [
          { key: "library_id", type: "string", required: true },
          { key: "cdn_hostname", type: "string", required: true },
        ]
      end

      def self.credential_fields
        [
          { key: "api_key", required: true, secret: true },
          { key: "token_auth_key", required: false, secret: true },
        ]
      end

      # Direct browser TUS upload with Bunny's SHA256 presigned auth headers
      def create_direct_upload(upload:, asset:, options: {})
        resp =
          api_request(
            method: :post,
            path: "/library/#{library_id}/videos",
            body: { title: upload.original_filename }.to_json,
          )
        parsed = parse_bunny_response!(resp)
        guid = parsed["guid"]

        expiration = (Time.now + 2.hours).to_i
        signature = Digest::SHA256.hexdigest("#{library_id}#{api_key}#{expiration}#{guid}")

        asset.update!(
          external_upload_id: guid,
          external_asset_id: guid,
          external_playback_id: guid,
          state: :pending_upload,
          started_at: Time.zone.now,
        )

        {
          upload_strategy: "tus",
          upload_url: TUS_ENDPOINT,
          headers: {
            "AuthorizationSignature" => signature,
            "AuthorizationExpire" => expiration.to_s,
            "VideoId" => guid,
            "LibraryId" => library_id,
          },
          external_upload_id: guid,
        }
      end

      def submit(asset)
        source_url =
          if Discourse.store.external?
            Discourse.store.signed_url_for_path(
              Discourse.store.get_path_for_upload(asset.upload),
              expires_in: 2.hours.to_i,
            )
          else
            UrlHelper.absolute(asset.upload.url)
          end

        resp =
          api_request(
            method: :post,
            path: "/library/#{library_id}/videos/fetch",
            body: { url: source_url, title: asset.upload.original_filename }.to_json,
          )
        parsed = parse_bunny_response!(resp)
        guid = parsed["id"] || parsed["guid"]

        asset.update!(
          external_asset_id: guid,
          external_playback_id: guid,
          state: :processing,
          started_at: Time.zone.now,
        )
        asset.publish_status_update!
        true
      rescue => e
        asset.update!(state: :failed, error_code: "bunny_error", error_message: e.message)
        asset.publish_status_update!
        false
      end

      def handle_webhook(request:)
        payload = JSON.parse(request.raw_post)
        guid = payload["VideoGuid"]
        return { handled: false, reason: "missing_guid" } if guid.blank?

        asset = VideoAsset.find_by(external_asset_id: guid, video_provider_id: provider.id)
        return { handled: false, reason: "asset_not_found" } if asset.nil?

        # Bunny Stream webhook status codes: 3 = finished, 4 = resolution finished, 5 = failed
        case payload["Status"].to_i
        when 3, 4
          poll_status(asset)
        when 5
          asset.update!(
            state: :failed,
            error_code: "bunny_encode_failed",
            error_message: "Bunny Stream encoding failed",
          )
          asset.publish_status_update!
        else
          asset.update!(state: :processing)
          asset.publish_status_update!
        end

        { handled: true, asset_token: asset.token, state: asset.state }
      end

      def poll_status(asset)
        guid = asset.external_asset_id
        return { state: :failed, error_code: "missing_guid" } if guid.blank?

        resp = api_request(method: :get, path: "/library/#{library_id}/videos/#{guid}")
        data = parse_bunny_response!(resp)
        status = data["status"].to_i

        if status == 3 || status == 4
          was_ready = asset.state_ready?
          asset.update!(
            state: :ready,
            progress_percent: 100,
            duration_ms:
              data["length"].present? ? (data["length"].to_f * 1000).round : asset.duration_ms,
            width: data["width"] || asset.width,
            height: data["height"] || asset.height,
            manifest_path: public_manifest_url(asset),
            completed_at: asset.completed_at || Time.zone.now,
            error_code: nil,
            error_message: nil,
          )
          if !was_ready
            if !asset.secure? && cdn_hostname.present?
              import_poster_from_url(asset, "https://#{cdn_hostname}/#{guid}/thumbnail.jpg")
            end
            asset.record_encode_usage!
            if provider.backup_to_store? && asset.source_backed_up_at.nil?
              Jobs.enqueue(:backup_video_source, video_asset_id: asset.id)
            end
          end
          asset.publish_status_update!
          { state: :ready, progress_percent: 100 }
        elsif status == 5
          {
            state: :failed,
            error_code: "bunny_encode_failed",
            error_message: "Bunny Stream encoding failed",
          }
        else
          pct = data["encodeProgress"].to_i.clamp(0, 99)
          asset.update!(state: :processing, progress_percent: pct)
          asset.publish_status_update!
          { state: :processing, progress_percent: pct }
        end
      end

      def delete_remote(storage_prefix:, external_asset_id:, external_upload_id: nil)
        guid = external_asset_id || external_upload_id
        return true if guid.blank?
        resp = api_request(method: :delete, path: "/library/#{library_id}/videos/#{guid}")
        resp.is_a?(Net::HTTPSuccess) || resp.code.to_i == 404
      end

      def fetch_backup_source_url(asset)
        guid = asset.external_asset_id
        return nil if guid.blank? || cdn_hostname.blank?
        "https://#{cdn_hostname}/#{guid}/original"
      end

      def public_manifest_url(asset)
        guid = asset.external_playback_id || asset.external_asset_id
        return nil if guid.blank? || cdn_hostname.blank?
        "https://#{cdn_hostname}/#{guid}/playlist.m3u8"
      end

      def playback_descriptor(asset, guardian:, expires_in: DEFAULT_PLAYBACK_TTL)
        expires_at = Time.zone.now + expires_in.seconds
        guid = asset.external_playback_id || asset.external_asset_id

        if !asset.secure?
          return(
            {
              token: asset.token,
              state: asset.state,
              auth_mode: "public",
              manifest_url: public_manifest_url(asset),
              dash_manifest_url: nil,
              fallback_mp4_url: "https://#{cdn_hostname}/#{guid}/play_720p.mp4",
              poster_url:
                asset.public_poster_url || "https://#{cdn_hostname}/#{guid}/thumbnail.jpg",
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

        token_key = credential_value("token_auth_key")
        if token_key.blank?
          raise Discourse::InvalidParameters.new(
                  "Bunny Stream token_auth_key is required for secure uploads",
                )
        end

        exp = Time.now.to_i + expires_in.to_i
        token_path = "/#{guid}/"
        signed_hash = Digest::SHA256.hexdigest("#{token_key}#{token_path}#{exp}")
        qs = "token=#{signed_hash}&expires=#{exp}&token_path=#{CGI.escape(token_path)}"

        {
          token: asset.token,
          state: asset.state,
          auth_mode: "provider_jwt",
          manifest_url: "https://#{cdn_hostname}/#{guid}/playlist.m3u8?#{qs}",
          dash_manifest_url: nil,
          fallback_mp4_url: "https://#{cdn_hostname}/#{guid}/play_720p.mp4?#{qs}",
          poster_url:
            signed_poster_url(asset, expires_in: expires_in) ||
              "https://#{cdn_hostname}/#{guid}/thumbnail.jpg?#{qs}",
          storyboard_url: nil,
          tracks: serialize_tracks(asset, playback_token: nil),
          renditions: asset.renditions,
          duration_ms: asset.duration_ms,
          width: asset.width,
          height: asset.height,
          has_audio: asset.has_audio,
          expires_at: expires_at.iso8601,
        }
      end

      def test_connection
        if library_id.blank? || api_key.blank?
          return { ok: false, message: "library_id and api_key are required" }
        end

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        resp =
          api_request(
            method: :get,
            path: "/library/#{library_id}/videos?itemsPerPage=1",
            timeout: 10,
          )
        latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

        if resp.is_a?(Net::HTTPSuccess)
          {
            ok: true,
            latency_ms: latency_ms,
            message: "Connected to Bunny Stream (#{latency_ms}ms)",
          }
        else
          { ok: false, latency_ms: latency_ms, message: "Bunny Stream returned HTTP #{resp.code}" }
        end
      rescue => e
        { ok: false, message: e.message }
      end

      private

      def library_id
        config_value("library_id").to_s
      end

      def cdn_hostname
        config_value("cdn_hostname").to_s.sub(%r{\Ahttps?://}, "").chomp("/")
      end

      def api_key
        credential_value("api_key").to_s
      end

      def api_request(method:, path:, body: nil, timeout: DEFAULT_HTTP_TIMEOUT)
        http_request(
          method: method,
          url: "#{API_BASE}#{path}",
          headers: {
            "AccessKey" => api_key,
            "Content-Type" => "application/json",
            "Accept" => "application/json",
          },
          body: body,
          timeout: timeout,
        )
      end

      def parse_bunny_response!(resp)
        parsed = JSON.parse(resp.body)
        unless resp.is_a?(Net::HTTPSuccess)
          raise StandardError,
                "Bunny Stream API error: #{parsed["Message"].presence || "HTTP #{resp.code}"}"
        end
        parsed
      end
    end
  end
end
