# frozen_string_literal: true

require "tempfile"

module Jobs
  # Streams a managed provider's master/mezzanine video file into Discourse's FileStore
  # asynchronously so users get instant direct-upload UX while retaining zero-lock-in backups.
  class BackupVideoSource < ::Jobs::Base
    sidekiq_options queue: "low", concurrency: 2

    MAX_WAITS_FOR_SOURCE = 8
    MAX_REDIRECTS = 3

    SourceTooLarge = Class.new(StandardError)

    def execute(args)
      asset = VideoAsset.includes(:upload, :video_provider).find_by(id: args[:video_asset_id])
      return if asset.blank? || !asset.state_ready? || asset.source_backed_up_at.present?
      return if !asset.video_provider.backup_to_store?

      backup_url = asset.adapter_instance.fetch_backup_source_url(asset)
      return wait_for_source(asset, args[:attempt].to_i) if backup_url.blank?

      upload = asset.upload
      return if upload.blank?

      tempfile = Tempfile.new(["video-backup-#{asset.token}", ".mp4"])
      tempfile.binmode

      bytes_written =
        stream_download(
          backup_url,
          tempfile,
          asset.adapter_instance.backup_source_headers,
          max_bytes: FileHelper.max_attachment_size_kb(upload.original_filename).kilobytes,
        )
      return if bytes_written <= 0

      tempfile.rewind
      url = Discourse.store.store_upload(tempfile, upload.reload, "video/mp4")

      upload.update!(
        url: url,
        filesize: bytes_written,
        extension: upload.extension.presence || "mp4",
      )
      # A change of the upload's security passes over an upload that has no file yet.
      Discourse.store.update_upload_access_control(upload.reload) if Discourse.store.external?
      asset.update!(source_backed_up_at: Time.zone.now)

      VideoUsageEvent.create!(
        video_provider_id: asset.video_provider_id,
        video_asset_id: asset.id,
        user_id: upload.user_id,
        event_type: :backup,
        duration_seconds: [(asset.duration_ms.to_i / 1000.0).ceil, 0].max,
        output_bytes: bytes_written,
        created_at: Time.zone.now,
      )
    rescue SourceTooLarge
      # Another try would be sent the same file.
      Rails.logger.warn(
        "Video #{asset.token}: the original its provider keeps is larger than a video may be here, so it is not copied to the store",
      )
    ensure
      tempfile&.close!
    end

    private

    # A provider prepares the original when asked for it, which takes longer the longer the
    # video is.
    def wait_for_source(asset, attempt)
      return if attempt >= MAX_WAITS_FOR_SOURCE

      Jobs.enqueue_in(
        (2**attempt).minutes,
        :backup_video_source,
        video_asset_id: asset.id,
        attempt: attempt + 1,
      )
    end

    # A browser sends a video straight to its provider, which may hold it to no size.
    def stream_download(url, io, headers, max_bytes:, redirects_left: MAX_REDIRECTS)
      uri = URI.parse(url)
      if !FinalDestination.new(url).validate_uri
        raise StandardError, "Backup download from a disallowed address"
      end

      bytes = 0
      redirected_to = nil
      FinalDestination::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: uri.scheme == "https",
        open_timeout: 15,
        read_timeout: 300,
      ) do |http|
        req = FinalDestination::HTTP::Get.new(uri.request_uri, headers)
        http.request(req) do |resp|
          if resp.is_a?(Net::HTTPRedirection) && resp["Location"].present?
            redirected_to = URI.join(url, resp["Location"])
          elsif !resp.is_a?(Net::HTTPSuccess)
            raise StandardError, "Backup download failed with HTTP #{resp.code}"
          else
            raise SourceTooLarge if resp["Content-Length"].to_i > max_bytes

            resp.read_body do |chunk|
              bytes += chunk.bytesize
              raise SourceTooLarge if bytes > max_bytes

              io.write(chunk)
            end
          end
        end
      end
      return bytes if redirected_to.nil?

      raise StandardError, "Backup download was redirected too many times" if redirects_left <= 0
      stream_download(
        redirected_to.to_s,
        io,
        # What the provider's host asks for is not sent on to another one.
        redirected_to.host == uri.host ? headers : {},
        max_bytes: max_bytes,
        redirects_left: redirects_left - 1,
      )
    end
  end
end
