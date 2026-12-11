# frozen_string_literal: true

class User::GrantBotRole
  include Service::Base

  params do
    attribute :bot_id, :integer
    attribute :role, :string
    attribute :timeframe, :string
    attribute :expires_at, :string
    attribute :expected_grant_id, :integer

    validates :bot_id, presence: true
    validates :role, inclusion: { in: BotRoleGrant.roles.keys }
    validates :timeframe, inclusion: { in: BotRoleGrant::TIMEFRAMES }
  end

  options do
    attribute :confirmation, :string
    attribute :confirmation_token, :string
  end

  policy :can_administer_bot_roles
  policy :confirmed_admin_grant

  transaction do
    # Lock bot (id <= 0) then human actor (id > 0) in ascending ID order,
    # matching ApiKey.with_authorized_target! and expiry locks.
    model :bot, :lock_bot
    model :actor, :lock_actor, optional: true
    policy :actor_can_administer_bot_roles
    model :existing_grant, optional: true
    policy :matches_expected_grant
    policy :can_apply_grant
    only_if(:admin_role?) { try(BotAdminConfirmation::Expired) { step :check_confirmation } }
    try(BotRoleGrant::InvalidDeadline) { step :calculate_deadline }
    only_if(:replacing_orphan?) { step :close_orphan }
    model :grant, :persist_grant
    only_if(:granting_new_role?) { step :grant_role }
    step :log_grant
    only_if(:admin_grant?) { step :invalidate_admin_confirmation }
  end

  private

  def can_administer_bot_roles(guardian:)
    guardian.can_manage_bot_roles?
  end

  def confirmed_admin_grant(params:, options:)
    !admin_role?(params:) ||
      (options.confirmation.in?(%w[email two_factor]) && options.confirmation_token.present?)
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

  def fetch_existing_grant(bot:, params:)
    bot.bot_role_grants.find_by(role: params.role)
  end

  def matches_expected_grant(params:, bot:, existing_grant:)
    if params.expected_grant_id
      existing_grant&.id == params.expected_grant_id && existing_grant.live?
    else
      !bot.public_send("#{params.role}?")
    end
  end

  def can_apply_grant(params:, actor:, guardian:, bot:)
    actor_guardian = Guardian.new(actor, guardian.request)
    if params.expected_grant_id
      actor_guardian.can_change_bot_role?(bot, params.role)
    else
      actor_guardian.can_grant_bot_role?(bot, params.role)
    end
  end

  def admin_role?(params:)
    params.role == "admin"
  end

  def check_confirmation(bot:, options:)
    BotAdminConfirmation.ensure_latest!(
      bot.id,
      options.confirmation_token,
      method: options.confirmation,
    )
  end

  def calculate_deadline(params:)
    now = Time.current
    context[:granted_at] = now
    context[:expires_at] = BotRoleGrant.deadline(params.timeframe, params.expires_at, now:)
  end

  def replacing_orphan?(params:, existing_grant:)
    granting_new_role?(params:) && existing_grant.present?
  end

  def close_orphan(existing_grant:, bot:)
    existing_grant.close!(actor: Discourse.system_user, reason: :orphaned)
    bot.reload
  end

  def persist_grant(params:, actor:, bot:, existing_grant:, granted_at:, expires_at:)
    if params.expected_grant_id
      existing_grant.update!(timeframe: params.timeframe, expires_at:)
      existing_grant
    else
      bot.bot_role_grants.create!(
        role: params.role,
        granted_by: actor,
        timeframe: params.timeframe,
        expires_at:,
        created_at: granted_at,
      )
    end
  end

  def granting_new_role?(params:)
    params.expected_grant_id.nil?
  end

  def grant_role(grant:)
    grant.grant_role!
  end

  def log_grant(grant:, actor:, options:, params:)
    grant.log_grant!(
      actor,
      confirmation: options.confirmation,
      changed: params.expected_grant_id.present?,
    )
  end

  def admin_grant?(grant:)
    grant.admin?
  end

  def invalidate_admin_confirmation(bot:)
    BotAdminConfirmation.invalidate!(bot.id)
  end
end
