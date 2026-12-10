# frozen_string_literal: true

module SecondFactor::Actions
  class GrantBotAdmin < Base
    def challenge_scope
      "bot:#{@opts.fetch(:bot_id)}:admin"
    end

    def no_second_factors_enabled!(_params)
      publish_intent("email")
      nil
    end

    def second_factor_auth_required!(_params)
      intent, token = publish_intent("two_factor")
      {
        callback_params: intent.merge(confirmation_token: token),
        redirect_url: intent[:redirect_url],
        description:
          I18n.t(
            "second_factor_auth.actions.grant_bot_admin.description",
            username: @opts.fetch(:username),
            timeframe:
              BotRoleGrant.timeframe_label(intent[:timeframe], expires_at: intent[:expires_at]),
          ),
      }
    end

    def second_factor_auth_completed!(intent)
      User::GrantBotRole.call(
        params: intent,
        guardian:,
        options: {
          confirmation: "two_factor",
          confirmation_token: intent.fetch(:confirmation_token),
        },
      ) do
        on_success { |bot:| BotRoleGrant::Intent.return_path(intent, bot, guardian) }
        on_failed_contract do |contract|
          raise Discourse::InvalidParameters, contract.errors.full_messages.to_sentence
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
        on_exceptions(BotAdminConfirmation::Expired) { raise BotRoleGrant::StaleGrant }
        on_exceptions { |error| raise error }
      end
    end

    private

    def publish_intent(method)
      bot = User.find_by(id: @opts.fetch(:bot_id))
      raise Discourse::NotFound if !bot
      BotAdminConfirmation.publish!(bot:, method:, guardian:, attributes: @opts.fetch(:attributes))
    end
  end
end
