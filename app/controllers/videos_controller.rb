# frozen_string_literal: true

require "digest/sha1"

class VideosController < ApplicationController
  include SecureUploadEndpointHelpers

  STORYBOARD_SPRITE_EXTENSIONS = %w[.jpg .jpeg .webp .png]

  requires_login only: %i[
                   create_direct_upload
                   open_resumable_upload
                   complete_direct_upload
                   cancel_direct_upload
                   create_track
                 ]
  skip_before_action :preload_json,
                     :check_xhr,
                     :redirect_to_login_if_required,
                     :redirect_to_profile_if_required,
                     only: %i[manifest local_media public_local_media storyboard track]
  skip_before_action :verify_authenticity_token,
                     only: %i[manifest local_media public_local_media storyboard track]
  # The browser's resumable-upload client makes this request itself, with no sign that a
  # script sent it.
  skip_before_action :check_xhr, only: :open_resumable_upload

  def create_direct_upload
    RateLimiter.new(
      current_user,
      "videos-direct-upload-per-minute",
      SiteSetting.max_uploads_per_minute,
      1.minute,
    ).performed!

    provider = VideoProvider.active_for_ingest
    if provider.blank? || !provider.storage_mode_provider_managed?
      return(
        render_json_error(I18n.t("video_platform.errors.direct_upload_not_configured"), status: 422)
      )
    end

    unless provider.within_credit_quota?
      return render_json_error(I18n.t("video_platform.errors.quota_exceeded"), status: 422)
    end

    filename = params.require(:filename).to_s
    filesize = params.require(:filesize).to_i
    duration_ms = params[:duration_ms].presence&.to_i
    for_private_message = ActiveModel::Type::Boolean.new.cast(params[:for_private_message])

    unless FileHelper.is_supported_video?(filename)
      return(
        render_json_error(I18n.t("video_platform.errors.unsupported_video_format"), status: 422)
      )
    end

    if duration_ms.present? && duration_ms > SiteSetting.video_max_duration_seconds * 1000
      return(
        render_json_error(
          I18n.t(
            "video_platform.errors.duration_exceeded",
            max_seconds: SiteSetting.video_max_duration_seconds,
          ),
          status: 422,
        )
      )
    end

    ext = File.extname(filename).delete_prefix(".").downcase.presence || "mp4"
    synthetic_sha1 =
      Digest::SHA1.hexdigest("video-direct:#{current_user.id}:#{SecureRandom.hex(20)}")

    upload =
      Upload.new(
        user_id: current_user.id,
        original_filename: filename,
        filesize: filesize,
        sha1: synthetic_sha1,
        extension: ext,
        url: "",
        skip_video_conversion: true,
        for_private_message: for_private_message,
      )
    upload.secure = UploadSecurity.new(upload, creating: true, type: "composer").should_be_secure?
    if upload.secure? && !provider.adapter_instance.protects_playback?
      return(
        render_json_error(
          I18n.t("video_platform.errors.secure_playback_not_configured"),
          status: 422,
        )
      )
    end
    return render_json_error(upload, status: 422) if !upload.save

    asset =
      VideoAsset.create!(
        upload: upload,
        video_provider: provider,
        state: :pending_upload,
        width: params[:width].presence&.to_i,
        height: params[:height].presence&.to_i,
        duration_ms: duration_ms,
      )

    session =
      begin
        provider.adapter_instance.create_direct_upload(upload: upload, asset: asset)
      rescue StandardError => e
        # The browser has nowhere to send the file, so nothing is kept of the upload.
        upload.destroy!
        Discourse.warn_exception(e, message: "Video provider refused an upload")
        return render_json_error(I18n.t("video_platform.errors.provider_unavailable"), status: 502)
      end

    render json: {
             upload_id: upload.id,
             short_url: upload.short_url,
             short_path: upload.short_path,
             original_filename: upload.original_filename,
             filesize: upload.filesize,
             extension: upload.extension,
             video_token: asset.token,
             upload_strategy: session[:upload_strategy],
             upload_url: session[:upload_url],
             headers: session[:headers] || {},
             chunk_size: session[:chunk_size],
           }
  end

  # Answers the request a resumable upload starts with, for providers that have their
  # customer open the upload rather than the browser.
  def open_resumable_upload
    VideoPlatform::OpenResumableUpload.call(service_params) do
      on_success do |upload_url:|
        head :created, :location => upload_url, "Tus-Resumable" => "1.0.0"
      end
      on_failed_contract { raise Discourse::InvalidParameters.new(:token) }
      on_model_not_found(:video_asset) { raise Discourse::NotFound }
      on_lock_not_acquired(:token) { head :conflict }
      on_failed_policy(:awaiting_its_file) do
        render_json_error(I18n.t("video_platform.errors.upload_already_started"), status: 409)
      end
      on_model_not_found(:upload_url) do |step|
        if step.exception
          Discourse.warn_exception(step.exception, message: "Video provider refused an upload")
        end
        render_json_error(I18n.t("video_platform.errors.provider_unavailable"), status: 502)
      end
    end
  end

  def complete_direct_upload
    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    raise Discourse::InvalidAccess if asset.upload.user_id != current_user.id && !guardian.is_staff?

    if asset.state_pending_upload?
      asset.update!(state: :queued)
      asset.publish_status_update!
      Jobs.enqueue_in(15.seconds, :poll_video_asset_status, video_asset_id: asset.id, attempt: 1)
    end

    render json: {
             id: asset.upload.id,
             url: asset.upload.url.presence || asset.upload.short_path,
             short_url: asset.upload.short_url,
             short_path: asset.upload.short_path,
             original_filename: asset.upload.original_filename,
             filesize: asset.upload.filesize,
             width: asset.width,
             height: asset.height,
             extension: asset.upload.extension,
             video_asset: VideoAssetSerializer.new(asset, scope: guardian, root: false).as_json,
           }
  end

  def cancel_direct_upload
    VideoPlatform::CancelDirectUpload.call(service_params) do
      on_success { head :no_content }
      on_failed_contract { raise Discourse::InvalidParameters.new(:token) }
      on_model_not_found(:video_asset) { raise Discourse::NotFound }
      on_failed_policy(:upload_not_in_use) do
        render_json_error(I18n.t("video_platform.errors.upload_in_use"), status: 409)
      end
    end
  end

  def status
    asset =
      VideoAsset.includes(:upload, :poster_upload, :video_provider, :video_tracks).find_by!(
        token: params[:token],
      )
    check_video_access!(asset)

    render json: VideoAssetSerializer.new(asset, scope: guardian, root: false).as_json
  end

  def playback
    asset =
      VideoAsset.includes(:upload, :poster_upload, :video_provider, :video_tracks).find_by!(
        token: params[:token],
      )
    check_video_access!(asset)

    unless asset.state_ready?
      return(
        render json: {
                 token: asset.token,
                 state: asset.state,
                 progress_percent: asset.progress_percent,
                 error_code: asset.error_code,
               },
               status: :conflict
      )
    end

    descriptor = asset.adapter_instance.playback_descriptor(asset, guardian: guardian)
    render json: descriptor
  end

  # Mode C dynamic HLS manifest rewriter for secure S3 & LocalStore deployments
  def manifest
    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    playback_token = authorize_media_request!(asset)

    rel_path = sanitize_media_path(params[:path])
    raise Discourse::NotFound if rel_path.blank? || !rel_path.end_with?(".m3u8")

    full_path = asset.storage_object_path(rel_path)
    playlist = asset.adapter_instance.read_storage_object(full_path)
    raise Discourse::NotFound if playlist.blank?

    adapter = asset.adapter_instance
    rewritten =
      VideoPlatform::HlsManifestRewriter.rewrite(
        playlist,
        current_playlist_rel_path: rel_path,
      ) do |resolved_rel, is_playlist|
        if is_playlist
          url = "#{Discourse.base_url}/videos/#{asset.token}/manifest/#{resolved_rel}"
          playback_token.present? ? "#{url}?pt=#{CGI.escape(playback_token)}" : url
        else
          adapter.signed_asset_file_url(
            asset,
            resolved_rel,
            expires_in: 1.hour.to_i,
            playback_token: playback_token.to_s,
          )
        end
      end

    response.headers["Cache-Control"] = "private, no-store"
    render plain: rewritten, content_type: "application/vnd.apple.mpegurl"
  end

  # Serves local-disk video segments/assets securely (for self-hosters without S3)
  def local_media
    raise Discourse::NotFound if Discourse.store.external?

    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    authorize_media_request!(asset)

    rel_path = sanitize_media_path(params[:path])
    raise Discourse::NotFound if rel_path.blank?

    full_path = asset.storage_object_path(rel_path)
    local_path = asset.adapter_instance.safe_local_storage_path(full_path)
    raise Discourse::NotFound if local_path.blank? || !File.file?(local_path)

    response.headers["Cache-Control"] = (
      if asset.secure?
        "private, max-age=300"
      else
        "public, max-age=31536000, immutable"
      end
    )
    send_file(local_path, type: content_type_for_media(rel_path), disposition: "inline")
  end

  # A web server set up to hand what is asked for under the uploads path to the site, other
  # than images, leaves the files of a video kept in the local store to be sent from here.
  def public_local_media
    raise Discourse::NotFound if !RailsMultisite::ConnectionManagement.has_db?(params[:site])

    RailsMultisite::ConnectionManagement.with_connection(params[:site]) do
      raise Discourse::NotFound if Discourse.store.external?

      shard, directory, rel_path = sanitize_media_path(params[:path]).to_s.split("/", 3)
      raise Discourse::NotFound if rel_path.blank?

      # The directory is named after the video's token, which is the column with an index.
      prefix = File.join(Discourse.store.upload_path.delete_prefix("/"), "videos", shard, directory)
      asset =
        VideoAsset
          .includes(:upload, :video_provider)
          .where(token: [directory, directory.sub(/-\h{8}\z/, "")])
          .find_by(storage_prefix: prefix)
      raise Discourse::NotFound if asset.blank? || asset.secure?

      local_path =
        asset.adapter_instance.safe_local_storage_path(asset.storage_object_path(rel_path))
      raise Discourse::NotFound if local_path.blank? || !File.file?(local_path)

      response.headers["Cache-Control"] = "public, max-age=31536000, immutable"
      send_file(local_path, type: content_type_for_media(rel_path), disposition: "inline")
    end
  end

  # A storyboard's index names its sprites by relative address, and a private store only
  # answers to an address signed for one file. So the index is served from here, where its
  # sprites are looked for next, and each of them is sent on to an address of its own.
  def storyboard
    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    playback_token = authorize_media_request!(asset)

    rel_path = sanitize_media_path(params[:path])
    raise Discourse::NotFound if rel_path.blank?

    if rel_path == asset.storyboard_vtt_path
      index = asset.adapter_instance.read_storage_object(asset.storage_object_path(rel_path))
      raise Discourse::NotFound if index.blank?

      response.headers["Cache-Control"] = "private, no-store"
      render plain: index, content_type: "text/vtt; charset=utf-8"
    elsif STORYBOARD_SPRITE_EXTENSIONS.include?(File.extname(rel_path).downcase)
      response.headers["Cache-Control"] = "private, max-age=300"
      redirect_to asset.adapter_instance.signed_asset_file_url(
                    asset,
                    rel_path,
                    expires_in: 1.hour.to_i,
                    playback_token: playback_token.to_s,
                  ),
                  allow_other_host: true
    else
      raise Discourse::NotFound
    end
  end

  def track
    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    authorize_media_request!(asset)

    video_track = asset.video_tracks.find(params[:track_id])
    vtt_content = video_track.content
    raise Discourse::NotFound if vtt_content.blank?

    response.headers["Cache-Control"] = asset.secure? ? "private, no-store" : "public, max-age=3600"
    render plain: vtt_content, content_type: "text/vtt; charset=utf-8"
  end

  def create_track
    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    raise Discourse::InvalidAccess if asset.upload.user_id != current_user.id && !guardian.is_staff?

    language = params.require(:language).to_s.strip
    label = params.require(:label).to_s.strip
    kind = params[:kind].presence || "captions"
    raise Discourse::InvalidParameters.new(:kind) if VideoTrack.kinds.exclude?(kind)
    raise Discourse::InvalidParameters.new(:language) if !language.match?(/\A[A-Za-z0-9-]{1,16}\z/)
    raise Discourse::InvalidParameters.new(:label) if label.length > 100
    vtt_body = params[:content].presence || params[:file]&.read

    if vtt_body.blank? || !vtt_body.lstrip.start_with?("WEBVTT")
      return render_json_error(I18n.t("video_platform.errors.invalid_vtt"), status: 422)
    end

    tempfile = Tempfile.new(["video-track-#{asset.token}-#{language}", ".vtt"])
    tempfile.write(vtt_body)
    tempfile.rewind

    upload =
      UploadCreator.new(
        tempfile,
        "#{asset.token}_#{language}.vtt",
        for_private_message: asset.upload.secure?,
      ).create_for(current_user.id)

    unless upload&.persisted?
      return(render_json_error(upload || I18n.t("video_platform.errors.invalid_vtt"), status: 422))
    end

    track = asset.video_tracks.find_or_initialize_by(kind: kind, language: language)
    track.assign_attributes(label: label, source: :uploaded, upload: upload)
    track.save!

    now = Time.zone.now
    UploadReference.insert_all(
      [
        {
          upload_id: upload.id,
          target_type: "Upload",
          target_id: asset.upload.id,
          created_at: now,
          updated_at: now,
        },
      ],
    )
    render json: VideoTrackSerializer.new(track, scope: guardian, root: false).as_json
  ensure
    tempfile&.close!
  end

  private

  def check_video_access!(asset)
    upload = asset.upload
    raise Discourse::NotFound if upload.blank?

    if SiteSetting.prevent_anons_from_downloading_files && current_user.nil?
      raise Discourse::InvalidAccess
    end

    check_secure_upload_permission(upload) if asset.secure?
  end

  def authorize_media_request!(asset)
    pt = params[:pt].to_s
    if pt.present?
      decoded =
        VideoPlatform::HmacSigner.verify_token(
          pt,
          secret: VideoPlatform::HmacSigner.playback_session_secret,
        )
      if decoded && decoded["scope"] == "playback" && decoded["asset_token"] == asset.token
        return pt
      end
      raise Discourse::InvalidAccess
    end

    check_video_access!(asset)
    nil
  end

  def sanitize_media_path(raw)
    return nil if raw.blank?
    parts = raw.to_s.split("/")
    if parts.empty? || parts.any? { |p| p.blank? || p == "." || p == ".." || p.include?("\\") }
      return nil
    end
    parts.join("/")
  end

  def content_type_for_media(path)
    case File.extname(path).downcase
    when ".m3u8"
      "application/vnd.apple.mpegurl"
    when ".mpd"
      "application/dash+xml"
    when ".m4s"
      "video/iso.segment"
    when ".mp4"
      "video/mp4"
    when ".vtt"
      "text/vtt; charset=utf-8"
    when ".jpg", ".jpeg"
      "image/jpeg"
    when ".webp"
      "image/webp"
    when ".png"
      "image/png"
    else
      "application/octet-stream"
    end
  end
end
