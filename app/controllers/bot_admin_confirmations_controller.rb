# frozen_string_literal: true

class BotAdminConfirmationsController < ApplicationController
  skip_before_action :check_xhr, :redirect_to_login_if_required, :redirect_to_profile_if_required
  before_action :add_noindex_header

  def show
    if guardian.bot_role_api_request? || guardian.shared_session_request? ||
         current_user&.is_impersonating
      raise Discourse::InvalidAccess.new(nil, nil, custom_message: "bot_roles.browser_required")
    end

    @confirmation = BotAdminConfirmation.find!(params[:token])
    actor = @confirmation.actor
    raise Discourse::InvalidAccess if current_user && current_user != actor
    @confirmation.ensure_intent_current!
    @deadline = @confirmation.role_deadline
    if request.post?
      @confirmation.confirm!
      @confirmed = true
    end

    @return_path = @confirmation.return_path
    respond_to do |format|
      format.json { render json: success_json.merge(redirect_url: @return_path) }
      format.html { render layout: "no_ember" }
    end
  rescue BotAdminConfirmation::Expired, BotRoleGrant::StaleGrant, BotRoleGrant::InvalidDeadline
    @expired = true
    respond_to do |format|
      format.json { render_json_error I18n.t("bot_roles.confirm.expired"), status: :gone }
      format.html { render layout: "no_ember", status: :gone }
    end
  end
end
