# frozen_string_literal: true

module Jobs
  class ExpireBotRoles < ::Jobs::Scheduled
    every 5.minutes

    def execute(_args)
      return if Discourse.readonly_mode?

      [BotRoleGrant.due, BotRoleGrant.orphaned].each do |grants|
        grants.in_batches do |batch|
          batch
            .pluck(:id, :user_id)
            .each do |grant_id, user_id|
              BotRoleGrant.expire_or_clean_up!(grant_id, user_id:)
            rescue StandardError => error
              Discourse.warn_exception(
                error,
                message: "Failed to expire bot role grant",
                env: {
                  bot_role_grant_id: grant_id,
                },
              )
            end
        end
      end
    end
  end
end
