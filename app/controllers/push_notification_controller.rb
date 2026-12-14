# frozen_string_literal: true

class PushNotificationController < ApplicationController
  layout false
  before_action :ensure_logged_in
  skip_before_action :preload_json

  def subscribe
    opt_in_id =
      with_authenticated_session do
        token_id = guardian.auth_token_id || raise(Discourse::InvalidAccess)
        PushNotificationPusher.subscribe(
          current_user,
          push_params,
          params[:send_confirmation],
          new_opt_in: params[:new_opt_in].to_s == "true",
          user_auth_token_id: token_id,
        )
      end
    render json: success_json.merge(opt_in_id:)
  end

  def renew
    with_authenticated_session do
      token_id = guardian.auth_token_id || raise(Discourse::InvalidAccess)
      PushNotificationPusher.renew(
        current_user,
        params.require(:old_endpoint),
        push_params,
        user_auth_token_id: token_id,
      )
    end
    head :no_content
  end

  def unsubscribe
    if params[:current_session] == "true"
      conflict =
        with_authenticated_session do
          token_id = guardian.auth_token_id || raise(Discourse::InvalidAccess)
          PushNotificationPusher.unsubscribe_session(
            current_user,
            params[:opt_in_id],
            user_auth_token_id: token_id,
          )
        end
      return render json: { opt_in_id: conflict.opt_in_id }, status: :conflict if conflict
      return head :no_content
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
