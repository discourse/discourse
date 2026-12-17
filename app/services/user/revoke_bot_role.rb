# frozen_string_literal: true

class User::RevokeBotRole
  include Service::Base
  include User::BotRoleAccess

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
    model :grant, :fetch_existing_grant, optional: true
    policy :matches_expected_grant
    policy :can_revoke_role
    step :revoke_grant
  end

  private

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
