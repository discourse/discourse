# frozen_string_literal: true

class BotRoleGrant < ActiveRecord::Base
  TIMEFRAMES = %w[day week month custom forever].freeze
  ROLE_ACTIONS = { "admin" => "admin", "moderator" => "moderation" }.freeze

  class InvalidDeadline < Discourse::InvalidParameters
  end

  class StaleGrant < Discourse::InvalidAccess
    def initialize
      super(nil, nil, custom_message: "bot_roles.stale_grant")
    end
  end

  belongs_to :user
  belongs_to :granted_by, class_name: "User", optional: true

  enum :role, { admin: 0, moderator: 1 }

  validates :timeframe, inclusion: { in: TIMEFRAMES }

  scope :due, -> { where(expires_at: ..Time.current) }
  scope :orphaned,
        -> do
          left_joins(:user).where(
            "users.id IS NULL OR (bot_role_grants.role = :admin AND NOT users.admin) OR (bot_role_grants.role = :mod AND NOT users.moderator)",
            admin: roles.fetch(:admin),
            mod: roles.fetch(:moderator),
          )
        end

  def self.manages_all_staff_roles?(bot, grants: nil)
    managed_roles = (grants || bot.bot_role_grants).map(&:role)
    roles.each_key.all? { |role| !bot.public_send("#{role}?") || managed_roles.include?(role) }
  end

  def self.deadline(timeframe, custom_deadline, now: Time.current)
    case timeframe
    when "day"
      now + 1.day
    when "week"
      now + 1.week
    when "month"
      now + 1.month
    when "forever"
      nil
    when "custom"
      begin
        deadline = Time.iso8601(custom_deadline.to_s) if custom_deadline.to_s.match?(
          /(?:Z|[+-]\d{2}:\d{2})\z/,
        )
      rescue ArgumentError
        deadline = nil
      end
      raise InvalidDeadline, :expires_at if !deadline || deadline <= now
      deadline.utc
    else
      raise Discourse::InvalidParameters.new(:timeframe)
    end
  end

  def self.format_deadline(deadline)
    I18n.l(deadline.utc, format: :utc_deadline)
  end

  def self.timeframe_label(timeframe, expires_at:)
    if timeframe == "custom" && expires_at
      I18n.t("bot_roles.timeframes.custom_until", date: format_deadline(Time.iso8601(expires_at)))
    else
      I18n.t("bot_roles.timeframes.#{timeframe}")
    end
  end

  def self.expire_or_clean_up!(grant_id, user_id:)
    user = User.find_by(id: user_id)
    if user
      user.with_lock do
        grant = user.bot_role_grants.find_by(id: grant_id)
        if grant && (!grant.flag_set? || grant.due?)
          grant.close!(actor: Discourse.system_user, reason: grant.flag_set? ? :expired : :orphaned)
        end
      end
    else
      where(id: grant_id, user_id:).delete_all
    end
  end

  def self.enforce_for_request!(user)
    return user if !user&.staff? || user.human? || user.is_system_user?

    # Read flags and deadlines in the same snapshot: a sweeper may have removed a grant
    # after this principal was loaded, leaving the in-memory flag set.
    states =
      User.uncached do
        User
          .where(id: user.id)
          .left_joins(:bot_role_grants)
          .pluck(
            "users.admin",
            "users.moderator",
            "bot_role_grants.id",
            "bot_role_grants.expires_at",
          )
      end
    raise Discourse::InvalidAccess if states.empty?

    admin, moderator = states.first
    now = Time.current
    due_ids =
      states.filter_map { |_, _, grant_id, expires_at| grant_id if expires_at && expires_at <= now }
    if due_ids.present?
      raise Discourse::InvalidAccess if Discourse.readonly_mode?
      due_ids.each { |grant_id| expire_or_clean_up!(grant_id, user_id: user.id) }
    end
    user.reload if due_ids.present? || user.admin? != admin || user.moderator? != moderator
    user
  rescue ActiveRecord::ReadOnlyError, PG::ReadOnlySqlTransaction
    raise Discourse::InvalidAccess
  rescue ActiveRecord::StatementInvalid => error
    raise unless error.cause.is_a?(PG::ReadOnlySqlTransaction)
    raise Discourse::InvalidAccess
  end

  def due?
    expires_at && expires_at <= Time.current
  end

  def flag_set?
    user.public_send("#{role}?")
  end

  def live?
    flag_set? && !due?
  end

  def grant_role!
    user.public_send("grant_#{ROLE_ACTIONS.fetch(role)}!")
  end

  def log_grant!(actor, confirmation:, changed:)
    details = audit_details
    details << I18n.t("bot_roles.audit.changed") if changed
    details << I18n.t("bot_roles.audit.confirmation.#{confirmation}") if confirmation
    StaffActionLogger.new(actor).public_send(
      "log_grant_#{ROLE_ACTIONS.fetch(role)}",
      user,
      details: details.join("\n"),
    )
  end

  def close!(actor:, reason:)
    revoked_at = Time.current
    user.public_send("revoke_#{ROLE_ACTIONS.fetch(role)}!") if flag_set?
    destroy!
    BotAdminConfirmation.invalidate!(user_id) if admin?
    log_close!(actor:, reason:, revoked_at:)
  end

  private

  def log_close!(actor:, reason:, revoked_at:)
    # An audit failure must not restore the expired privileges. A savepoint also
    # isolates database errors from the transaction changing the flag and groups.
    self
      .class
      .transaction(requires_new: true) do
        details = audit_details << I18n.t("bot_roles.audit.reason.#{reason}")
        logger = StaffActionLogger.new(actor)
        if admin? && reason != :orphaned
          audit = KeyAudit.new(self, through: revoked_at)
          logger.log_revoke_admin(
            user,
            details: details.join("\n"),
            context: audit.context,
            new_value: audit.log_value,
          )
        else
          logger.public_send(
            "log_revoke_#{ROLE_ACTIONS.fetch(role)}",
            user,
            details: details.join("\n"),
          )
        end
      end
  rescue StandardError => error
    raise if reason == :revoked
    Discourse.warn_exception(
      error,
      message: "Failed to audit bot role cleanup",
      env: {
        bot_role_grant_id: id,
      },
    )
  end

  def audit_details
    [
      I18n.t("bot_roles.audit.timeframe", timeframe: I18n.t("bot_roles.timeframes.#{timeframe}")),
      (I18n.t("bot_roles.audit.ends", date: expires_at.utc.iso8601) if expires_at),
      I18n.t(
        "bot_roles.audit.granted_by",
        username: granted_by ? "@#{granted_by.username}" : "##{granted_by_id}",
      ),
    ].compact
  end
end

# == Schema Information
#
# Table name: bot_role_grants
#
#  id            :bigint           not null, primary key
#  expires_at    :datetime
#  role          :integer          not null
#  timeframe     :string           not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  granted_by_id :integer          not null
#  user_id       :integer          not null
#
# Indexes
#
#  index_bot_role_grants_on_expires_at        (expires_at) WHERE (expires_at IS NOT NULL)
#  index_bot_role_grants_on_user_id_and_role  (user_id,role) UNIQUE
#
