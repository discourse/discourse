# frozen_string_literal: true

require "base64"
require "digest"
require "openssl"

module VideoPlatform
  module Adapters
    class BunnyStreamAdapter < BaseAdapter
      ADAPTER_NAME = "bunny_stream"
      API_BASE = "https://video.bunnycdn.com"
      TUS_ENDPOINT = "https://video.bunnycdn.com/tusupload"
      # Status codes of the video resource, which differ from the codes webhooks carry.
      VIDEO_STATUS_FINISHED = 4
      VIDEO_STATUS_FAILURES = [5, 6].freeze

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
          { key: "read_only_api_key", required: false, secret: true },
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
            signed_upload_url(asset.upload, expires_in: 2.hours.to_i)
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
        guid = parsed["id"].presence || parsed["guid"].presence
        # The API reference does not promise the id of the video a fetch creates.
        raise StandardError, "Bunny Stream did not say which video it created" if guid.blank?

        asset.update!(
          external_asset_id: guid,
          external_playback_id: guid,
          state: :processing,
          started_at: Time.zone.now,
        )
        asset.publish_status_update!
        true
      rescue TemporaryFailure
        raise
      rescue => e
        asset.update!(state: :failed, error_code: "bunny_error", error_message: e.message)
        asset.publish_status_update!
        false
      end

      def handle_webhook(request:)
        verify_webhook_signature!(request)

        payload = JSON.parse(request.raw_post)
        guid = payload["VideoGuid"]
        return { handled: false, reason: "missing_guid" } if guid.blank?

        asset = find_webhook_asset(external_asset_id: guid)
        return { handled: false, reason: "asset_not_found" } if asset.nil?
        return { handled: false, reason: "already_ready" } if asset.state_ready?

        # A webhook says that a video changed, and little of what it became.
        result = poll_status(asset)
        if result[:state] == :failed
          asset.update!(
            state: :failed,
            error_code: result[:error_code],
            error_message: result[:error_message],
          )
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

        if status == VIDEO_STATUS_FINISHED
          duration_ms = (data["length"].to_f * 1000).round if data["length"].present?
          if reject_overlong!(asset, duration_ms)
            return(
              { state: :failed, error_code: asset.error_code, error_message: asset.error_message }
            )
          end

          was_ready = asset.state_ready?
          asset.update!(
            state: :ready,
            progress_percent: 100,
            duration_ms: duration_ms || asset.duration_ms,
            width: data["width"] || asset.width,
            height: data["height"] || asset.height,
            manifest_path: public_manifest_url(asset),
            completed_at: asset.completed_at || Time.zone.now,
            error_code: nil,
            error_message: nil,
          )
          if !was_ready
            if !asset.secure? && cdn_hostname.present?
              import_poster_from_url(asset, cdn_url(guid, "thumbnail.jpg"), headers: site_referer)
            end
            asset.record_encode_usage!
            if provider.backup_to_store? && asset.source_backed_up_at.nil?
              Jobs.enqueue(:backup_video_source, video_asset_id: asset.id)
            end
          end
          asset.publish_status_update!
          { state: :ready, progress_percent: 100 }
        elsif VIDEO_STATUS_FAILURES.include?(status)
          {
            state: :failed,
            error_code: "bunny_encode_failed",
            error_message: "Bunny Stream encoding failed",
          }
        else
          pct = data["encodeProgress"].to_i.clamp(0, 99)
          record_progress!(asset, progress_percent: pct)
          { state: :processing, progress_percent: pct }
        end
      end

      def delete_remote(storage_prefix:, external_asset_id:, external_upload_id: nil)
        guid = external_asset_id || external_upload_id
        return true if guid.blank?
        resp = api_request(method: :delete, path: "/library/#{library_id}/videos/#{guid}")
        resp.is_a?(Net::HTTPSuccess) || resp.code.to_i == 404
      end

      # The original is only served by a library set to play videos before they are encoded.
      def fetch_backup_source_url(asset)
        guid = asset.external_asset_id
        return nil if guid.blank? || cdn_hostname.blank?
        cdn_url(guid, "original")
      end

      def backup_source_headers
        site_referer
      end

      # Token authentication is a setting of the whole library, so its key being here means
      # every video needs signed URLs, and its absence that none can be restricted.
      def signs_all_playback?
        token_auth_key.present?
      end

      def protects_playback?
        signs_all_playback?
      end

      # Playback is restricted for a whole library or for none of it, so without the key
      # a video stays open to anyone who has its address.
      def sync_security(asset, secure:)
        !secure || protects_playback?
      end

      def public_manifest_url(asset)
        guid = asset.external_playback_id || asset.external_asset_id
        return nil if guid.blank? || cdn_hostname.blank?
        "https://#{cdn_hostname}/#{guid}/playlist.m3u8"
      end

      def playback_descriptor(asset, guardian:, expires_in: DEFAULT_PLAYBACK_TTL)
        expires_at = Time.zone.now + expires_in.seconds
        guid = asset.external_playback_id || asset.external_asset_id

        if !signs_all_playback?
          if asset.secure?
            raise Discourse::InvalidParameters.new(
                    "Bunny Stream token_auth_key is required for secure uploads",
                  )
          end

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

        signed_url = ->(file) { cdn_url(guid, file, expires_at:) }

        {
          token: asset.token,
          state: asset.state,
          auth_mode: "provider_jwt",
          manifest_url: signed_url.call("playlist.m3u8"),
          dash_manifest_url: nil,
          fallback_mp4_url: signed_url.call("play_720p.mp4"),
          poster_url:
            asset.public_poster_url || signed_poster_url(asset, expires_in: expires_in) ||
              signed_url.call("thumbnail.jpg"),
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

      def token_auth_key
        credential_value("token_auth_key").to_s
      end

      # The library signs the body of a webhook with its read-only API key.
      def verify_webhook_signature!(request)
        secret = credential_value("read_only_api_key")
        if secret.blank?
          raise Discourse::InvalidAccess.new(
                  "The key that signs webhooks is not configured for this provider",
                )
        end

        valid =
          request.headers["X-BunnyStream-Signature-Version"] == "v1" &&
            request.headers["X-BunnyStream-Signature-Algorithm"] == "hmac-sha256" &&
            ActiveSupport::SecurityUtils.secure_compare(
              OpenSSL::HMAC.hexdigest("SHA256", secret, request.raw_post),
              request.headers["X-BunnyStream-Signature"].to_s,
            )
        raise Discourse::InvalidAccess.new("Invalid Bunny Stream webhook signature") if !valid
      end

      # The token rides in the path rather than the query so that the segments a playlist
      # names relative to itself are covered by it too.
      def cdn_url(guid, file, expires_at: 1.hour.from_now)
        return "https://#{cdn_hostname}/#{guid}/#{file}" if !signs_all_playback?

        expires = expires_at.to_i
        token_path = "/#{guid}/"
        digest =
          OpenSSL::HMAC.digest(
            "SHA256",
            token_auth_key,
            "#{token_path}#{expires}token_path=#{token_path}",
          )
        token = "HS256-#{Base64.urlsafe_encode64(digest, padding: false)}"

        "https://#{cdn_hostname}/bcdn_token=#{token}&expires=#{expires}" \
          "&token_path=#{CGI.escape(token_path)}/#{guid}/#{file}"
      end

      # A library can turn away requests that name no page they come from. A browser playing
      # a video names the site; so does the site when it fetches a file for itself.
      def site_referer
        { "Referer" => "#{Discourse.base_url}/" }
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
        raise_if_busy!(resp)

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
