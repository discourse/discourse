# frozen_string_literal: true

require "digest/sha1"

class VideosController < ApplicationController
  MAX_PENDING_DIRECT_UPLOADS = 10

  requires_login only: %i[
                   create_direct_upload
                   open_resumable_upload
                   complete_direct_upload
                   cancel_direct_upload
                   create_track
                 ]
  skip_before_action :preload_json, :check_xhr, :redirect_to_profile_if_required, only: :track
  # The browser's resumable-upload client makes this request itself, with no sign that a
  # script sent it.
  skip_before_action :check_xhr, only: :open_resumable_upload

  def create_direct_upload
    raise Discourse::InvalidAccess if !guardian.can_upload_external?

    RateLimiter.new(
      current_user,
      "videos-direct-upload-per-minute",
      SiteSetting.max_uploads_per_minute,
      1.minute,
    ).performed!

    if VideoAsset.sent_directly_by(current_user).where(state: :pending_upload).count >=
         MAX_PENDING_DIRECT_UPLOADS
      return(
        render_json_error(
          I18n.t("video_platform.errors.too_many_pending_uploads"),
          status: :too_many_requests,
        )
      )
    end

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
    raise Discourse::InvalidParameters.new(:filesize) if filesize <= 0
    duration_ms = params[:duration_ms].presence&.to_i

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
      )
    return render_json_error(upload, status: 422) if !upload.save
    UserUpload.find_or_create_by!(user_id: current_user.id, upload_id: upload.id)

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
    if SiteSetting.secure_uploads?
      return(
        render_json_error(I18n.t("video_platform.errors.direct_upload_not_configured"), status: 422)
      )
    end

    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    raise Discourse::InvalidAccess if asset.upload.user_id != current_user.id

    if asset.state_pending_upload?
      asset.update!(state: :queued)
      asset.publish_status_update!
    end
    if !asset.state_ready? && !asset.state_failed? && !asset.state_deleted?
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

  def track
    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    check_video_access!(asset)

    video_track = asset.video_tracks.find(params[:track_id])
    vtt_content = video_track.content
    raise Discourse::NotFound if vtt_content.blank?

    response.headers["Cache-Control"] = (
      if SiteSetting.login_required? || SiteSetting.prevent_anons_from_downloading_files ||
           asset.upload.access_control_post_id.present?
        "private, no-store"
      else
        "public, max-age=3600"
      end
    )
    render plain: vtt_content, content_type: "text/vtt; charset=utf-8"
  end

  def create_track
    RateLimiter.new(
      current_user,
      "videos-create-track-per-minute",
      SiteSetting.max_uploads_per_minute,
      1.minute,
    ).performed!

    asset = VideoAsset.includes(:upload, :video_provider).find_by!(token: params[:token])
    ensure_can_caption_video!(asset)

    language = params.require(:language).to_s.strip
    label = params.require(:label).to_s.strip
    kind = params[:kind].presence || "captions"
    raise Discourse::InvalidParameters.new(:kind) if VideoTrack.kinds.exclude?(kind)
    raise Discourse::InvalidParameters.new(:language) if !language.match?(/\A[A-Za-z0-9-]{1,16}\z/)
    raise Discourse::InvalidParameters.new(:label) if label.length > 100
    max_size = SiteSetting.max_attachment_size_kb.kilobytes
    if params[:content].blank? && params[:file].respond_to?(:size) &&
         params[:file].size.to_i > max_size
      return(
        render_json_error(
          I18n.t(
            "upload.attachments.too_large_humanized",
            max_size: ActiveSupport::NumberHelper.number_to_human_size(max_size),
          ),
          status: 422,
        )
      )
    end

    vtt_body = params[:content].presence || params[:file]&.read

    if vtt_body.blank? || !vtt_body.lstrip.start_with?("WEBVTT")
      return render_json_error(I18n.t("video_platform.errors.invalid_vtt"), status: 422)
    end

    if vtt_body.bytesize > max_size
      return(
        render_json_error(
          I18n.t(
            "upload.attachments.too_large_humanized",
            max_size: ActiveSupport::NumberHelper.number_to_human_size(max_size),
          ),
          status: 422,
        )
      )
    end

    track = asset.video_tracks.find_or_initialize_by(kind: kind, language: language)
    track.assign_attributes(label: label, source: :uploaded)
    return render_json_error(track, status: 422) if !track.valid?

    tempfile = Tempfile.new(["video-track-#{asset.token}-#{language}", ".vtt"])
    tempfile.binmode
    tempfile.write(vtt_body)
    tempfile.rewind

    # The file is named and checked here, so it is not held to the extensions a site
    # lets its members upload.
    upload =
      UploadCreator.new(
        tempfile,
        "#{asset.token}_#{language}.vtt",
        skip_validations: true,
      ).create_for(current_user.id)

    unless upload&.persisted?
      return(render_json_error(upload || I18n.t("video_platform.errors.invalid_vtt"), status: 422))
    end

    track.upload = upload
    unless track.save
      upload.destroy
      return render_json_error(track, status: 422)
    end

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
    raise Discourse::InvalidAccess if !guardian.can_see_upload?(upload)
  end

  # Staff may caption a video of another user, but only one they may watch.
  def ensure_can_caption_video!(asset)
    return if asset.upload.user_id == current_user.id
    raise Discourse::InvalidAccess if !guardian.is_staff?

    check_video_access!(asset)
  end
end
