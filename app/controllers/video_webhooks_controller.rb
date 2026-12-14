# frozen_string_literal: true

class VideoWebhooksController < ApplicationController
  skip_before_action :preload_json,
                     :check_xhr,
                     :redirect_to_login_if_required,
                     :redirect_to_profile_if_required,
                     :verify_authenticity_token

  def receive
    RateLimiter.new(nil, "video-webhooks:#{request.remote_ip}", 120, 1.minute).performed!

    provider = VideoProvider.find_by(id: params[:provider_id])
    return render json: { error: "provider_not_found" }, status: :not_found if provider.blank?

    result = provider.adapter_instance.handle_webhook(request: request)
    render json: result, status: :ok
  rescue Discourse::InvalidAccess => e
    render json: { error: e.message }, status: :forbidden
  rescue JSON::ParserError
    render json: { error: "invalid_json" }, status: :bad_request
  rescue NotImplementedError
    render json: { error: "webhooks_not_supported" }, status: :not_found
  end
end
