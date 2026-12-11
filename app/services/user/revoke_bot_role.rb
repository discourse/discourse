# frozen_string_literal: true

class User::RevokeBotRole
  include Service::Base

  params do
    attribute :bot_id, :integer
    attribute :role, :string
    attribute :expected_grant_id, :integer

    validates :bot_id, presence: true
    validates :role, inclusion: { in: BotRoleGrant.roles.keys }
  end

  policy :can_administer_bot_roles

  transaction do
    model :bot, :lock_bot
    model :actor, :lock_actor, optional: true
    policy :actor_can_administer_bot_roles
    model :grant, optional: true
    policy :matches_expected_grant
    policy :can_revoke_role
    step :revoke_grant
  end

  private

  def can_administer_bot_roles(guardian:)
    guardian.can_manage_bot_roles?
  end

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

  def fetch_grant(bot:, params:)
    bot.bot_role_grants.find_by(role: params.role)
  end

  def matches_expected_grant(params:, grant:)
    !params.expected_grant_id || grant&.id == params.expected_grant_id
  end

  def can_revoke_role(bot:, params:, actor:, guardian:)
    Guardian.new(actor, guardian.request).can_revoke_bot_role?(bot, params.role)
  end

  def revoke_grant(actor:, grant:)
    grant.close!(actor:, reason: :revoked)
  end
end
