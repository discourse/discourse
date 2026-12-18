# frozen_string_literal: true

class Admin::BotRolesController < Admin::AdminController
  before_action :ensure_browser_admin
  before_action :load_bot

  rescue_from SecondFactor::AuthManager::SecondFactorRequired do |error|
    render json: { second_factor_challenge_nonce: error.nonce }, status: :forbidden
  end

  rescue_from BotRoleGrant::InvalidDeadline do
    render_json_error I18n.t("bot_roles.invalid_deadline"), status: :bad_request
  end

  def update
    attributes = params.permit(:timeframe, :expires_at, :return_to, :return_id)
    if params[:role] == "admin"
      confirmation =
        run_second_factor!(
          SecondFactor::Actions::GrantBotAdmin,
          action_data: {
            bot_id: @bot.id,
            username: @bot.username,
            attributes: attributes.to_h,
          },
        )
      render json:
               success_json.merge(
                 email_confirmation_required: confirmation.no_second_factors_enabled?,
                 redirect_url: confirmation.data,
               )
    else
      intent = BotRoleGrant::Intent.prepare(bot: @bot, role: params[:role], guardian:, attributes:)
      User::GrantBotRole.call(params: intent, guardian:) do
        on_failed_contract do |contract|
          render_json_error contract.errors.full_messages, status: :bad_request
        end
        on_model_not_found(:bot) { |result| raise(result.exception || Discourse::NotFound) }
        on_failed_policy(:matches_expected_grant) { raise BotRoleGrant::StaleGrant }
        %i[
          can_administer_bot_roles
          actor_can_administer_bot_roles
          confirmed_admin_grant
          can_apply_grant
        ].each { |policy| on_failed_policy(policy) { raise Discourse::InvalidAccess } }
        on_model_not_found(:grant) { |result| raise(result.exception || Discourse::NotFound) }
        on_exceptions { |error| raise error }
        on_success { render json: success_json }
      end
    end
  end

  def destroy
    User::RevokeBotRole.call(params: { bot_id: @bot.id, role: params[:role] }, guardian:) do
      on_success { head :no_content }
      on_failed_contract do |contract|
        render_json_error contract.errors.full_messages, status: :bad_request
      end
      on_model_not_found(:bot) { |result| raise(result.exception || Discourse::NotFound) }
      on_failed_policy(:matches_expected_grant) { raise BotRoleGrant::StaleGrant }
      %i[can_administer_bot_roles actor_can_administer_bot_roles can_revoke_role].each do |policy|
        on_failed_policy(policy) { raise Discourse::InvalidAccess }
      end
    end
  end

  private

  def ensure_browser_admin
    if guardian.bot_role_api_request?
      raise Discourse::InvalidAccess.new(nil, nil, custom_message: "bot_roles.browser_required")
    end
    guardian.ensure_can_manage_bot_roles!
  end

  def load_bot
    @bot = User.find_by(id: params[:user_id])
    raise Discourse::NotFound if !@bot&.bot? || @bot.is_system_user?
  end
end
