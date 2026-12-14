# frozen_string_literal: true

require "net/http"
require "uri"
require "tempfile"
require "fileutils"

module VideoPlatform
  module Adapters
    class BaseAdapter
      DEFAULT_LADDER_HEIGHTS = [360, 720, 1080, 1440, 2160].freeze
      DEFAULT_MAX_HEIGHT = 2160
      DEFAULT_HTTP_TIMEOUT = 30
      POSTER_EXTENSIONS = %w[.jpg .jpeg .png .webp].freeze
      MAX_POSTER_BYTES = 10.megabytes

      # A provider that was not reached, or that says it is busy. Nothing came of the
      # request, so it is worth another try.
      TemporaryFailure = Class.new(StandardError)
      OutputTooLarge = Class.new(StandardError)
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

      def validate_config(_errors)
      end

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

      def public_manifest_url(asset)
        asset.public_url_for_relative_path(asset.manifest_path)
      end

      def public_storyboard_url(asset)
        asset.public_url_for_relative_path(asset.storyboard_vtt_path)
      end

      def public_fallback_mp4_url(asset)
        asset.public_url_for_relative_path(asset.fallback_mp4_path)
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

      def read_storage_object(full_path, max_bytes: nil)
        return nil if full_path.blank?

        if Discourse.store.external?
          body = Discourse.store.s3_helper.object(full_path).get.body
          if max_bytes
            data = body.read(max_bytes + 1)
            return nil if data.nil? || data.bytesize > max_bytes
            data.force_encoding(Encoding::BINARY)
          else
            # Bytes, as a local file is read: the client would hand an image out marked as text.
            body.read.force_encoding(Encoding::BINARY)
          end
        else
          local_path = safe_local_storage_path(full_path)
          return nil if local_path.nil? || !File.file?(local_path)
          return nil if max_bytes && File.size(local_path) > max_bytes
          File.binread(local_path)
        end
      rescue Aws::S3::Errors::NoSuchKey
        nil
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

      def write_local_storage_object(full_path, io, max_bytes: nil)
        local_path = safe_local_storage_path(full_path)
        raise Discourse::InvalidParameters.new("Invalid video storage path") if local_path.nil?

        FileUtils.mkdir_p(File.dirname(local_path))
        written = 0
        File.open(local_path, "wb") do |f|
          while (chunk = io.read(65_536))
            written += chunk.bytesize
            if max_bytes && written > max_bytes
              raise OutputTooLarge, "Video output exceeds maximum size"
            end
            f.write(chunk)
          end
        end
        local_path
      rescue OutputTooLarge
        FileUtils.rm_f(local_path)
        raise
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
          keys = s3_helper.list("#{prefix.chomp("/")}/").map(&:key)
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
        upload.update_columns(url: "")
        true
      rescue => e
        Discourse.warn_exception(e, message: "Failed to prune source video upload #{upload.id}")
        false
      end

      def import_poster_from_storage(asset, relative_poster_path)
        return nil if relative_poster_path.blank?

        ext = File.extname(relative_poster_path).downcase
        return nil if !POSTER_EXTENSIONS.include?(ext)

        full_path = asset.storage_object_path(relative_poster_path)
        bytes = read_storage_object(full_path, max_bytes: MAX_POSTER_BYTES)
        return nil if bytes.blank?

        import_poster_bytes(asset, bytes: bytes, filename: "poster_#{asset.token}#{ext}")
      rescue => e
        Discourse.warn_exception(
          e,
          message: "Failed to import video poster from storage for asset #{asset.id}",
        )
        nil
      end

      def import_poster_from_url(asset, url, headers: {})
        return nil if url.blank?
        resp = http_request(method: :get, url: url, headers: headers)
        return nil unless resp.is_a?(Net::HTTPSuccess) && resp.body.present?
        return nil if resp.body.bytesize > MAX_POSTER_BYTES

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

      # A provider that is sent a file by the browser is the first to learn how long the
      # video is, so the limit is held to what it measured. A video over it is not kept.
      def reject_overlong!(asset, duration_ms, record_usage: true)
        max_seconds = SiteSetting.video_max_duration_seconds
        return false if asset.state_ready? || duration_ms.to_i <= max_seconds * 1000

        storage_prefix = asset.storage_prefix
        external_asset_id = asset.external_asset_id
        external_upload_id = asset.external_upload_id
        terminal = VideoAsset.states.values_at(:ready, :failed, :deleted)

        updated =
          VideoAsset
            .where(id: asset.id)
            .where.not(state: terminal)
            .update_all(
              state: VideoAsset.states[:failed],
              error_code: "duration_exceeded",
              error_message: I18n.t("video_platform.errors.duration_exceeded", max_seconds:),
              duration_ms: duration_ms,
              storage_prefix: nil,
              external_asset_id: nil,
              external_upload_id: nil,
              updated_at: Time.zone.now,
            )
        return false if updated == 0

        asset.reload
        asset.record_encode_usage! if record_usage
        asset.publish_status_update!

        cleanup_args = {
          video_provider_id: provider.id,
          storage_prefix: storage_prefix,
          external_asset_id: external_asset_id,
          external_upload_id: external_upload_id,
        }.compact_blank
        Jobs.enqueue(:delete_video_asset_storage, cleanup_args) if cleanup_args.size > 1
        true
      end

      def import_poster_bytes(asset, bytes:, filename:)
        tempfile = Tempfile.new(["video-poster-#{asset.token}", File.extname(filename)])
        tempfile.binmode
        tempfile.write(bytes)
        tempfile.rewind

        creator = UploadCreator.new(tempfile, filename, type: "thumbnail")
        poster_upload = creator.create_for(asset.upload.user_id)
        if poster_upload&.persisted?
          asset.update!(poster_upload_id: poster_upload.id)
          asset.link_poster_to_references!
          poster_upload
        end
      ensure
        tempfile&.close!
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
        in_progress = VideoAsset.states.values_at(:pending_upload, :queued, :probing, :processing)
        updates = attrs.merge(state: VideoAsset.states[:processing], updated_at: Time.zone.now)
        updates[:progress_percent] = progress_percent.to_i.clamp(0, 99) if progress_percent

        return if VideoAsset.where(id: asset.id, state: in_progress).update_all(updates) == 0

        asset.reload
        asset.publish_status_update!
      end

      def config_value(key, default = nil)
        val = provider.config[key.to_s]
        val.nil? || val == "" ? default : val
      end

      def credential_value(key)
        provider.credentials[key.to_s]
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
        max_h = config_value("max_height", DEFAULT_MAX_HEIGHT).to_i
        heights = config_value("ladder_heights")
        list = heights.is_a?(Array) && heights.any? ? heights.map(&:to_i) : DEFAULT_LADDER_HEIGHTS
        list.select { |h| h > 0 && h <= max_h }.sort.uniq
      end
    end
  end
end
