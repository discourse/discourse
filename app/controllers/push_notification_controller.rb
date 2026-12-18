# frozen_string_literal: true

class PushNotificationController < ApplicationController
  layout false
  before_action :ensure_logged_in
  skip_before_action :preload_json

  def subscribe
    # A tab can outlive its login and would otherwise act for whoever signed in since.
    if params[:user_id].present? && params[:user_id].to_s != current_user.id.to_s
      raise Discourse::InvalidAccess
    end

    registered =
      with_authenticated_session do
        token_id = guardian.auth_token_id || raise(Discourse::InvalidAccess)
        PushNotificationPusher.subscribe(
          current_user,
          push_params,
          params[:send_confirmation],
          user_auth_token_id: token_id,
          known_endpoint: params[:known_endpoint],
        )
      end
    render json: success_json.merge(registered:)
  end

  def unsubscribe
    if params[:current_session].to_s == "true"
      token_id = guardian.auth_token_id || raise(Discourse::InvalidAccess)
      current_user.push_subscriptions.where(user_auth_token_id: token_id).delete_all
      return render json: success_json
    end

    PushSubscription.validate_endpoint!(push_params[:endpoint])
    PushNotificationPusher.unsubscribe(current_user, push_params)
    render json: success_json
  end

  private

  def push_params
    params.require(:subscription).permit(:endpoint, keys: %i[p256dh auth])
  end
end
