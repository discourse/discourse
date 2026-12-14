# frozen_string_literal: true

class VideoTranscoderCallbacksController < ApplicationController
  skip_before_action :preload_json,
                     :check_xhr,
                     :redirect_to_login_if_required,
                     :redirect_to_profile_if_required,
                     :verify_authenticity_token

  before_action :authenticate_transcoder_job!

  # Streams local-store source file to remote worker when Discourse is not using S3
  def source
    raise Discourse::NotFound if Discourse.store.external?

    local_path = Discourse.store.path_for(@asset.upload)
    raise Discourse::NotFound if local_path.blank? || !File.file?(local_path)

    send_file(local_path, disposition: "attachment", filename: @asset.upload.original_filename)
  end

  # Issues batch presigned S3 PUT URLs (or authenticated local PUT URLs) for worker outputs
  def presign_outputs
    files = params[:files]
    unless files.is_a?(Array) && files.any? && files.length <= 5000
      return render json: { error: "files array required (1..5000)" }, status: :bad_request
    end

    uploads =
      @adapter.presign_outputs(
        @asset,
        files: files.map { |f| f.respond_to?(:to_unsafe_h) ? f.to_unsafe_h : f },
        callback_token: @callback_token,
      )

    render json: { uploads: uploads }
  rescue Discourse::InvalidParameters => e
    render json: { error: e.message }, status: :bad_request
  end

  # Receives worker output files directly when Discourse runs on LocalStore
  def upload_output
    raise Discourse::NotFound if Discourse.store.external?

    rel_path = @adapter.sanitize_relative_output_path(params[:path])
    return render json: { error: "invalid_path" }, status: :bad_request if rel_path.blank?

    max_bytes = FileHelper.max_attachment_size_kb(@asset.upload.original_filename).kilobytes
    if request.content_length.to_i > max_bytes
      return render json: { error: "output_too_large" }, status: :payload_too_large
    end

    full_path = @asset.storage_object_path(rel_path)
    @adapter.write_local_storage_object(full_path, request.body, max_bytes: max_bytes)

    render json: { ok: true, path: rel_path }
  rescue VideoPlatform::Adapters::BaseAdapter::OutputTooLarge
    render json: { error: "output_too_large" }, status: :payload_too_large
  rescue Discourse::InvalidParameters => e
    render json: { error: e.message }, status: :bad_request
  end

  # Receives probe metadata and progress updates; can instruct worker to abort early
  def progress
    state = params[:state].to_s
    pct = params[:progress_percent].presence&.to_i
    probe = params[:probe]

    updates = {}
    updates[:state] = state if %w[probing processing].include?(state)
    updates[:progress_percent] = pct.clamp(0, 99) if pct.present?

    if probe.present?
      duration_ms = probe[:duration_ms].presence&.to_i
      if duration_ms.present? && duration_ms > SiteSetting.video_max_duration_seconds * 1000
        @asset.update!(
          state: :failed,
          error_code: "duration_exceeded",
          error_message:
            I18n.t(
              "video_platform.errors.duration_exceeded",
              max_seconds: SiteSetting.video_max_duration_seconds,
            ),
          duration_ms: duration_ms,
        )
        @asset.publish_status_update!
        return(
          render json: {
                   abort: true,
                   error_code: "duration_exceeded",
                 },
                 status: :unprocessable_entity
        )
      end

      updates[:duration_ms] = duration_ms if duration_ms.present?
      updates[:width] = probe[:width].to_i if probe[:width].present?
      updates[:height] = probe[:height].to_i if probe[:height].present?
      updates[:frame_rate] = probe[:frame_rate].to_f if probe[:frame_rate].present?
      updates[:has_audio] = ActiveModel::Type::Boolean.new.cast(probe[:has_audio]) unless probe[
        :has_audio
      ].nil?
      updates[:source_codec] = probe[:source_codec].to_s.truncate(64) if probe[
        :source_codec
      ].present?
      updates[:hdr_format] = probe[:hdr_format].to_s.truncate(32) if probe[:hdr_format].present?
    end

    if updates.any? && !@asset.state_ready? && !@asset.state_failed?
      @asset.update!(updates)
      @asset.publish_status_update!
    end

    render json: { ok: true, abort: false }
  end

  # Finalizes completed (or failed) transcode job
  def complete
    return render json: { ok: true, state: "ready", token: @asset.token } if @asset.state_ready?

    if params[:state].to_s == "failed"
      @asset.update!(
        state: :failed,
        error_code: params[:error_code].to_s.presence || "transcode_failed",
        error_message: params[:error_message].to_s,
      )
      @asset.publish_status_update!
      return render json: { ok: true, state: "failed" }
    end

    manifest_path = @adapter.sanitize_relative_output_path(params[:manifest_path])
    if manifest_path.blank?
      return render json: { error: "manifest_path required" }, status: :bad_request
    end

    duration_ms = params[:duration_ms].presence&.to_i || @asset.duration_ms
    max_seconds = SiteSetting.video_max_duration_seconds
    if duration_ms.to_i > max_seconds * 1000
      @asset.update!(
        state: :failed,
        error_code: "duration_exceeded",
        error_message: I18n.t("video_platform.errors.duration_exceeded", max_seconds:),
        duration_ms: duration_ms,
      )
      @asset.publish_status_update!
      if @asset.storage_prefix.present?
        Jobs.enqueue(
          :delete_video_asset_storage,
          video_provider_id: @asset.video_provider_id,
          storage_prefix: @asset.storage_prefix,
        )
      end
      return(
        render json: { ok: false, error_code: "duration_exceeded" }, status: :unprocessable_entity
      )
    end

    dash_path =
      (
        if params[:dash_manifest_path].present?
          @adapter.sanitize_relative_output_path(params[:dash_manifest_path])
        else
          nil
        end
      )
    fallback_path =
      (
        if params[:fallback_mp4_path].present?
          @adapter.sanitize_relative_output_path(params[:fallback_mp4_path])
        else
          nil
        end
      )
    storyboard_path =
      (
        if params[:storyboard_vtt_path].present?
          @adapter.sanitize_relative_output_path(params[:storyboard_vtt_path])
        else
          nil
        end
      )
    poster_path =
      (
        if params[:poster_path].present?
          @adapter.sanitize_relative_output_path(params[:poster_path])
        else
          nil
        end
      )

    renditions =
      Array(params[:renditions]).map do |r|
        h = r.respond_to?(:to_unsafe_h) ? r.to_unsafe_h : r
        h.slice("height", "width", "bitrate", "codec", "playlist")
      end

    @asset.update!(
      state: :ready,
      progress_percent: 100,
      manifest_path: manifest_path,
      dash_manifest_path: dash_path,
      fallback_mp4_path: fallback_path,
      storyboard_vtt_path: storyboard_path,
      blurhash: params[:blurhash].presence&.to_s&.truncate(64),
      width: params[:width].presence&.to_i || @asset.width,
      height: params[:height].presence&.to_i || @asset.height,
      duration_ms: params[:duration_ms].presence&.to_i || @asset.duration_ms,
      frame_rate: params[:frame_rate].presence&.to_f || @asset.frame_rate,
      has_audio:
        (
          if params[:has_audio].nil?
            @asset.has_audio
          else
            ActiveModel::Type::Boolean.new.cast(params[:has_audio])
          end
        ),
      source_codec: params[:source_codec].presence&.to_s&.truncate(64) || @asset.source_codec,
      hdr_format: params[:hdr_format].presence&.to_s&.truncate(32) || @asset.hdr_format,
      total_output_bytes: params[:total_output_bytes].presence&.to_i,
      renditions: renditions,
      error_code: nil,
      error_message: nil,
    )

    if @asset.claim_completion!
      @adapter.import_poster_from_storage(@asset, poster_path) if poster_path.present?
      @asset.record_encode_usage!
    end
    @asset.publish_status_update!

    render json: { ok: true, state: "ready", token: @asset.token }
  end

  private

  def authenticate_transcoder_job!
    @asset = VideoAsset.includes(:upload, :video_provider).find_by(token: params[:token])
    return render json: { error: "asset_not_found" }, status: :not_found if @asset.blank?

    adapter = @asset.adapter_instance
    unless adapter.is_a?(VideoPlatform::Adapters::RemoteTranscoderAdapter)
      return render json: { error: "invalid_provider" }, status: :forbidden
    end

    auth_header = request.headers["Authorization"].to_s
    @callback_token =
      if auth_header.start_with?("Bearer ")
        auth_header.delete_prefix("Bearer ").strip
      else
        params[:token_auth].presence || params[:token_param].presence ||
          request.query_parameters["token"].to_s
      end

    decoded = adapter.verify_callback_token(@callback_token, asset_token: @asset.token)
    return render json: { error: "unauthorized" }, status: :unauthorized if decoded.nil?

    @adapter = adapter
  end
end
