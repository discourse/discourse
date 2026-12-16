# frozen_string_literal: true

module User::BotRoleAccess
  private

  def can_administer_bot_roles(guardian:)
    guardian.can_manage_bot_roles?
  end

  # Lock bot then human actor in ascending ID order, matching ApiKey.with_authorized_target!.
  def lock_bot(params:)
    User.uncached { User.bot_users.lock.find_by(id: params.bot_id) }
  end

  def lock_actor(guardian:)
    User.uncached { User.human_users.lock.find_by(id: guardian.user.id) }
  end

  def actor_can_administer_bot_roles(actor:, guardian:)
    actor.present? && !guardian.user.is_impersonating &&
      Guardian.new(actor, guardian.request).can_manage_bot_roles?
  end

  def fetch_existing_grant(bot:, params:)
    bot.bot_role_grants.find_by(role: params.role)
  end
end
