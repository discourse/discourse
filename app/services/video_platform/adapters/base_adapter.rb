# frozen_string_literal: true

require "net/http"
require "uri"
require "tempfile"
require "fileutils"

module VideoPlatform
  module Adapters
    class BaseAdapter
      DEFAULT_LADDER_HEIGHTS = [360, 540, 720, 1080].freeze
      DEFAULT_PLAYBACK_TTL = 1.hour.to_i
      DEFAULT_HTTP_TIMEOUT = 30

      # A provider that was not reached, or that says it is busy. Nothing came of the
      # request, so it is worth another try.
      TemporaryFailure = Class.new(StandardError)
      UNREACHABLE_ERRORS = [
        Net::OpenTimeout,
        SocketError,
        Errno::ECONNREFUSED,
        Errno::EHOSTUNREACH,
        Errno::ENETUNREACH,
      ].freeze

      attr_reader :provider

      def initialize(provider)
        @provider = provider
      end

      def self.storage_mode
        :discourse_store
      end

      def self.capabilities
        {
          hls_cmaf: false,
          dash: false,
          progressive_mp4: false,
          storyboard: false,
          auto_captions: false,
          hdr_tonemap: false,
          av1: false,
          direct_upload: false,
          backup_export: false,
          webhooks: false,
        }
      end

      def self.config_schema
        []
      end

      def self.credential_fields
        []
      end

      # Admin input arrives as strings whatever the field's type, so it is cast here.
      # Blank values are dropped so the adapter's defaults apply.
      def self.normalize_config(raw)
        raw = raw.to_h.stringify_keys
        config_schema.each_with_object({}) do |field, config|
          value = cast_config_value(raw[field[:key]], field[:type])
          config[field[:key]] = value if !value.nil?
        end
      end

      def self.cast_config_value(value, type)
        case type
        when "boolean"
          ActiveModel::Type::Boolean.new.cast(value)
        when "integer"
          Integer(value.to_s.strip, exception: false)
        when "array"
          items = value.is_a?(Array) ? value : value.to_s.split(",")
          items.map { |item| item.to_s.strip }.reject(&:blank?).presence
        else
          value.to_s.strip.presence
        end
      end
      private_class_method :cast_config_value

      def submit(_asset)
        raise NotImplementedError, "#{self.class} must implement #submit"
      end

      def create_direct_upload(upload:, asset:, options: {})
        raise NotImplementedError, "#{self.class} does not support direct provider uploads"
      end

      # Returns the URL a browser sends a direct upload's bytes to, for providers that hand
      # it out through a resumable upload opened on the browser's behalf.
      def open_resumable_upload(_asset)
        nil
      end

      def handle_webhook(request:)
        raise NotImplementedError, "#{self.class} must implement #handle_webhook"
      end

      def poll_status(_asset)
        { state: :processing }
      end

      def cancel(_asset)
        true
      end

      def delete_remote(storage_prefix:, external_asset_id:, external_upload_id: nil)
        delete_storage_prefix(storage_prefix) if storage_prefix.present?
        true
      end

      def fetch_backup_source_url(_asset)
        nil
      end

      def backup_source_headers
        {}
      end

      def test_connection
        { ok: true, message: "OK", capabilities: self.class.capabilities }
      end

      # Whether the provider can be made to refuse playback to those not allowed to see a video.
      def protects_playback?
        true
      end

      # Whether every video needs signed URLs, for a provider that restricts playback for all
      # of its videos or none.
      def signs_all_playback?
        false
      end

      # Brings the provider's access restrictions in line with the upload's. Returns false
      # when that could not be done, so that it is tried again.
      def sync_security(asset, secure:)
        return true if !provider.storage_mode_discourse_store? || asset.storage_prefix.blank?
        return true if !Discourse.store.external?

        s3_store = Discourse.store
        s3_helper = s3_store.s3_helper
        s3_helper
          .list(asset.storage_prefix)
          .each { |obj| s3_store.update_file_access_control(obj.key, secure) }
        true
      end

      def public_manifest_url(asset)
        asset.public_url_for_relative_path(asset.manifest_path)
      end

      def public_storyboard_url(asset)
        asset.public_url_for_relative_path(asset.storyboard_vtt_path)
      end

      def public_fallback_mp4_url(asset)
        asset.public_url_for_relative_path(asset.fallback_mp4_path)
      end

      def playback_descriptor(asset, guardian:, expires_in: DEFAULT_PLAYBACK_TTL)
        expires_at = Time.zone.now + expires_in.seconds

        if !asset.secure?
          return(
            {
              token: asset.token,
              state: asset.state,
              auth_mode: "public",
              manifest_url: public_manifest_url(asset),
              dash_manifest_url: asset.public_url_for_relative_path(asset.dash_manifest_path),
              fallback_mp4_url: public_fallback_mp4_url(asset),
              poster_url: asset.public_poster_url,
              storyboard_url: public_storyboard_url(asset),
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

        # Playlists name their files by relative address, which carries no authorization. So
        # they are served by the site, rewritten to give each file an address that is let in.
        playback_token = issue_playback_token(asset, guardian:, expires_in:)

        manifest_url =
          if asset.manifest_path.present?
            "#{Discourse.base_url}/videos/#{asset.token}/manifest/#{asset.manifest_path}?pt=#{CGI.escape(playback_token)}"
          end

        {
          token: asset.token,
          state: asset.state,
          auth_mode: "manifest_rewriter",
          manifest_url: manifest_url,
          dash_manifest_url: nil,
          fallback_mp4_url:
            signed_asset_file_url(
              asset,
              asset.fallback_mp4_path,
              expires_in: expires_in,
              playback_token: playback_token,
            ),
          poster_url: signed_poster_url(asset, expires_in: expires_in),
          storyboard_url: authorized_storyboard_url(asset, playback_token: playback_token),
          tracks: serialize_tracks(asset, playback_token: playback_token),
          renditions: asset.renditions,
          duration_ms: asset.duration_ms,
          width: asset.width,
          height: asset.height,
          has_audio: asset.has_audio,
          expires_at: expires_at.iso8601,
        }
      end

      # Storage helpers shared by discourse_store adapters

      # Every encode of a video gets a place of its own. The files of an encode that is being
      # replaced stay playable until they are removed, and removing them leaves the new ones.
      def storage_prefix_for(asset)
        shard = asset.token[0, 2]
        directory = "#{asset.token}-#{SecureRandom.hex(4)}"
        if Discourse.store.external?
          if Rails.configuration.multisite
            File.join(
              "uploads",
              RailsMultisite::ConnectionManagement.current_db,
              "videos",
              shard,
              directory,
            )
          else
            File.join("videos", shard, directory)
          end
        else
          File.join(Discourse.store.upload_path.delete_prefix("/"), "videos", shard, directory)
        end
      end

      def read_storage_object(full_path)
        return nil if full_path.blank?

        if Discourse.store.external?
          obj = Discourse.store.s3_helper.object(full_path)
          return nil unless obj.exists?
          # Bytes, as a local file is read: the client would hand an image out marked as text.
          obj.get.body.read.force_encoding(Encoding::BINARY)
        else
          local_path = safe_local_storage_path(full_path)
          return nil if local_path.nil? || !File.file?(local_path)
          File.binread(local_path)
        end
      end

      def storage_object_exists?(full_path)
        return false if full_path.blank?

        if Discourse.store.external?
          Discourse.store.s3_helper.object(full_path).exists?
        else
          local_path = safe_local_storage_path(full_path)
          local_path.present? && File.file?(local_path)
        end
      end

      def write_local_storage_object(full_path, io)
        local_path = safe_local_storage_path(full_path)
        raise Discourse::InvalidParameters.new("Invalid video storage path") if local_path.nil?

        FileUtils.mkdir_p(File.dirname(local_path))
        File.open(local_path, "wb") { |f| IO.copy_stream(io, f) }
        local_path
      end

      def safe_local_storage_path(full_path)
        base_dir =
          File.expand_path(
            File.join(
              Discourse.store.public_dir,
              Discourse.store.upload_path.delete_prefix("/"),
              "videos",
            ),
          )
        candidate = File.expand_path(File.join(Discourse.store.public_dir, full_path.to_s))
        return nil unless candidate.start_with?("#{base_dir}/")
        candidate
      end

      def delete_storage_prefix(prefix)
        return if prefix.blank?

        if Discourse.store.external?
          s3_helper = Discourse.store.s3_helper
          keys = s3_helper.list(prefix).map(&:key)
          keys.each_slice(1000) { |slice| s3_helper.delete_objects(slice) }
        else
          base_dir =
            File.expand_path(
              File.join(
                Discourse.store.public_dir,
                Discourse.store.upload_path.delete_prefix("/"),
                "videos",
              ),
            )
          target_dir = File.expand_path(File.join(Discourse.store.public_dir, prefix))
          FileUtils.rm_rf(target_dir) if target_dir.start_with?("#{base_dir}/")
        end
      end

      def archive_source_upload(upload)
        return false if upload.blank? || upload.url.blank?
        return true if !Discourse.store.external?

        s3_store = Discourse.store
        s3_store.s3_helper.upsert_tag(
          # The stored URL carries the multisite prefix that a computed path lacks.
          upload.url.sub("#{s3_store.absolute_base_url}/", ""),
          tag_key: "discourse-video-archive",
          tag_value: "true",
        )
        true
      rescue => e
        Discourse.warn_exception(
          e,
          message: "Failed to tag source video upload #{upload.id} for archival",
        )
        false
      end

      def prune_source_upload(upload)
        return false if upload.blank? || upload.url.blank?
        Discourse.store.remove_upload(upload)
        true
      rescue => e
        Discourse.warn_exception(e, message: "Failed to prune source video upload #{upload.id}")
        false
      end

      def import_poster_from_storage(asset, relative_poster_path)
        return nil if relative_poster_path.blank?
        full_path = asset.storage_object_path(relative_poster_path)
        bytes = read_storage_object(full_path)
        return nil if bytes.blank?

        ext = File.extname(relative_poster_path).presence || ".jpg"
        import_poster_bytes(asset, bytes: bytes, filename: "poster_#{asset.token}#{ext}")
      end

      def import_poster_from_url(asset, url, headers: {})
        return nil if url.blank?
        resp = http_request(method: :get, url: url, headers: headers)
        return nil unless resp.is_a?(Net::HTTPSuccess) && resp.body.present?

        ext =
          case resp["content-type"].to_s
          when /png/i
            ".png"
          when /webp/i
            ".webp"
          else
            ".jpg"
          end
        import_poster_bytes(asset, bytes: resp.body, filename: "poster_#{asset.token}#{ext}")
      rescue => e
        Discourse.warn_exception(
          e,
          message: "Failed to import video poster from URL for asset #{asset.id}",
        )
        nil
      end

      def import_poster_bytes(asset, bytes:, filename:)
        tempfile = Tempfile.new(["video-poster-#{asset.token}", File.extname(filename)])
        tempfile.binmode
        tempfile.write(bytes)
        tempfile.rewind

        creator =
          UploadCreator.new(
            tempfile,
            filename,
            type: "thumbnail",
            for_private_message: asset.upload.secure?,
          )
        poster_upload = creator.create_for(asset.upload.user_id)
        if poster_upload&.persisted?
          if asset.upload.secure? && !poster_upload.secure?
            poster_upload.update_secure_status(source: "video_asset_poster", override: true)
          end
          asset.update!(poster_upload_id: poster_upload.id)
          asset.link_poster_to_references!
          poster_upload
        end
      ensure
        tempfile&.close!
      end

      def authorized_storyboard_url(asset, playback_token:)
        return nil if asset.storyboard_vtt_path.blank?

        "#{Discourse.base_url}/videos/#{asset.token}/storyboard/#{asset.storyboard_vtt_path}?pt=#{CGI.escape(playback_token)}"
      end

      def signed_asset_file_url(asset, relative_path, expires_in:, playback_token:)
        return nil if relative_path.blank?
        full_path = asset.storage_object_path(relative_path)
        return nil if full_path.blank?

        if !Discourse.store.external?
          "#{Discourse.base_url}/videos/#{asset.token}/local-media/#{relative_path}?pt=#{CGI.escape(playback_token)}"
        elsif cdn_hmac_enabled?
          cdn_authorized_url(asset, relative_path, expires_in:)
        else
          Discourse.store.signed_url_for_path(
            full_path,
            expires_in: expires_in,
            include_content_disposition: false,
          )
        end
      end

      protected

      # Signs from the stored URL, which carries the multisite prefix that a computed path lacks.
      def signed_upload_url(upload, expires_in:)
        Discourse.store.signed_url_for_path(
          upload.url,
          expires_in: expires_in,
          include_content_disposition: false,
        )
      end

      # Anyone can reach the webhook endpoint, so an event only counts for assets of this provider.
      def find_webhook_asset(token: nil, **external_ids)
        scope = VideoAsset.where(video_provider_id: provider.id)
        asset = scope.find_by(token: token) if token.present?
        external_ids.each do |column, value|
          break if asset
          asset = scope.find_by(column => value) if value.present?
        end
        asset
      end

      def require_webhook_secret!
        secret = credential_value("webhook_secret")
        if secret.blank?
          raise Discourse::InvalidAccess.new("Webhook secret is not configured for this provider")
        end
        secret
      end

      # Providers redeliver and reorder events; a late progress event must not reopen a finished asset.
      def record_progress!(asset, progress_percent: nil, **attrs)
        return if asset.state_ready? || asset.state_deleted?

        attrs[:progress_percent] = progress_percent.to_i.clamp(0, 99) if progress_percent
        asset.update!(state: :processing, **attrs)
        asset.publish_status_update!
      end

      # A provider that is sent a file by the browser is the first to learn how long the
      # video is, so the limit is held to what it measured. A video over it is not kept.
      def reject_overlong!(asset, duration_ms)
        max_seconds = SiteSetting.video_max_duration_seconds
        return false if asset.state_ready? || duration_ms.to_i <= max_seconds * 1000

        asset.update!(
          state: :failed,
          error_code: "duration_exceeded",
          error_message: I18n.t("video_platform.errors.duration_exceeded", max_seconds:),
          duration_ms: duration_ms,
        )
        asset.publish_status_update!
        Jobs.enqueue(
          :delete_video_asset_storage,
          video_provider_id: provider.id,
          external_asset_id: asset.external_asset_id,
          external_upload_id: asset.external_upload_id,
        )
        true
      end

      def config_value(key, default = nil)
        val = provider.config[key.to_s]
        val.nil? || val == "" ? default : val
      end

      def credential_value(key)
        provider.credentials[key.to_s]
      end

      def issue_playback_token(asset, guardian:, expires_in:)
        VideoPlatform::HmacSigner.issue_token(
          payload: {
            asset_token: asset.token,
            user_id: guardian.user&.id,
            scope: "playback",
          },
          secret: VideoPlatform::HmacSigner.playback_session_secret,
          expires_in: expires_in,
        )
      end

      def cdn_hmac_enabled?
        SiteSetting.video_cdn_auth_mode == "hmac_query" &&
          SiteSetting.video_cdn_auth_secret.present? && SiteSetting.Upload.s3_cdn_url.present?
      end

      # The token lets in every file of the video, and goes on the address of each one.
      def cdn_authorized_url(asset, relative_path, expires_in:)
        signed =
          VideoPlatform::HmacSigner.sign_cdn_path(
            path_prefix: "/#{asset.storage_prefix}/",
            secret: SiteSetting.video_cdn_auth_secret,
            expires_in: expires_in,
          )
        append_query(
          asset.public_url_for_relative_path(relative_path),
          "token=#{signed[:token]}&exp=#{signed[:exp]}",
        )
      end

      def append_query(url, qs)
        return nil if url.blank?
        sep = url.include?("?") ? "&" : "?"
        "#{url}#{sep}#{qs}"
      end

      def signed_poster_url(asset, expires_in:)
        return nil if asset.poster_upload.blank?
        if Discourse.store.external?
          signed_upload_url(asset.poster_upload, expires_in: expires_in)
        else
          UrlHelper.cook_url(asset.poster_upload.url, secure: asset.secure?)
        end
      end

      # A track of a secure video is read through the site wherever the video itself plays
      # from, as a track that was uploaded is kept in the site's own store.
      def serialize_tracks(asset, playback_token:)
        asset.video_tracks.map do |track|
          url =
            if !asset.secure?
              track.public_url
            elsif playback_token.present?
              "#{Discourse.base_url}/videos/#{asset.token}/tracks/#{track.id}?pt=#{CGI.escape(playback_token)}"
            end

          {
            id: track.id,
            kind: track.kind,
            language: track.language,
            label: track.label,
            source: track.source,
            url: url,
          }
        end
      end

      def http_request(
        method:,
        url:,
        headers: {},
        body: nil,
        timeout: DEFAULT_HTTP_TIMEOUT,
        validate_uri: true
      )
        uri = URI.parse(url)
        if %w[http https].exclude?(uri.scheme) || uri.host.blank?
          raise Discourse::InvalidParameters.new("Invalid video provider URL")
        end
        if validate_uri && !FinalDestination.new(url).validate_uri
          raise Discourse::InvalidParameters.new("Disallowed video provider URL")
        end

        http = FinalDestination::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = [timeout, 15].min
        http.read_timeout = timeout
        # The HTTP stubbing library swaps in a client without this attribute.
        http.total_timeout = timeout if http.respond_to?(:total_timeout=)

        req_class =
          case method.to_sym
          when :get
            Net::HTTP::Get
          when :post
            Net::HTTP::Post
          when :put
            Net::HTTP::Put
          when :delete
            Net::HTTP::Delete
          else
            raise ArgumentError, "Unsupported HTTP method: #{method}"
          end

        req = req_class.new(uri.request_uri)
        headers.each { |k, v| req[k] = v }
        req.body = body if body
        http.request(req)
      rescue *UNREACHABLE_ERRORS => e
        raise TemporaryFailure, "Video provider not reached: #{e.class}"
      end

      def raise_if_busy!(resp)
        code = resp.code.to_i
        raise TemporaryFailure, "Video provider answered HTTP #{code}" if code == 429 || code >= 500
      end

      def configured_ladder_heights
        max_h = config_value("max_height", 1080).to_i
        heights = config_value("ladder_heights")
        list = heights.is_a?(Array) && heights.any? ? heights.map(&:to_i) : DEFAULT_LADDER_HEIGHTS
        list.select { |h| h > 0 && h <= max_h }.sort.uniq
      end
    end
  end
end
