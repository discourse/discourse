# frozen_string_literal: true

class BotRoleGrant::Intent
  def self.prepare(bot:, role:, guardian:, attributes:)
    bot.with_lock { prepare_locked(bot:, role:, guardian:, attributes:) }
  end

  def self.prepare_locked(bot:, role:, guardian:, attributes:)
    actor = User.uncached { User.human_users.lock.find_by(id: guardian.user.id) }
    raise Discourse::InvalidAccess if !actor || guardian.user.is_impersonating

    actor_guardian = Guardian.new(actor, guardian.request)
    if actor_guardian.can_change_bot_role?(bot, role)
      expected_grant_id = bot.bot_role_grants.find_by!(role:).id
    elsif !actor_guardian.can_grant_bot_role?(bot, role)
      raise Discourse::InvalidAccess
    end

    timeframe = attributes[:timeframe]
    deadline = BotRoleGrant.deadline(timeframe, attributes[:expires_at])
    name = attributes[:return_to]
    resource_id = attributes[:return_id]
    path = BotRoleGrant::ReturnDestination.registered_path(bot, actor_guardian, name, resource_id)
    {
      bot_id: bot.id,
      role:,
      timeframe:,
      expires_at: (deadline.utc.iso8601(6) if timeframe == "custom"),
      expected_grant_id:,
      return_to: (name if path),
      return_id: (resource_id.to_i if path),
      redirect_url: path || BotRoleGrant::ReturnDestination.bot_path(bot),
    }
  end

  def self.return_path(intent, bot, guardian)
    BotRoleGrant::ReturnDestination.resolve(bot, guardian, intent[:return_to], intent[:return_id])
  end
end
