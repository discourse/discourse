# frozen_string_literal: true

class BotRoleGrant::KeyAudit
  LIMIT = 20
  MARKER = "bot-role-key-audit:"

  def self.last_for(user)
    log =
      UserHistory
        .where(action: UserHistory.actions[:revoke_admin], target_user_id: user.id)
        .where("new_value LIKE ?", "#{MARKER}%")
        .order(id: :desc)
        .first
    read(log) if log
  end

  def self.read(log)
    unless log.action == UserHistory.actions[:revoke_admin] && log.new_value&.start_with?(MARKER)
      return
    end

    audit = JSON.parse(log.new_value.delete_prefix(MARKER), symbolize_names: true)
    audit if audit.is_a?(Hash)
  rescue JSON::ParserError
    nil
  end

  def initialize(grant, through:)
    @grant = grant
    @through = through
  end

  def summary
    {
      count:,
      created_by_id: @grant.user_id,
      created_from: @grant.created_at.utc.iso8601(6),
      created_through: @through.utc.iso8601(6),
    }
  end

  def log_value
    MARKER + summary.to_json
  end

  def context
    return I18n.t("bot_roles.audit.no_keys") if count.zero?

    list =
      keys
        .order(:id)
        .limit(LIMIT)
        .pluck(:id, :description, :revoked_at, :expires_at)
        .map do |id, description, revoked_at, expires_at|
          I18n.t(
            "bot_roles.audit.key",
            id:,
            description: description.to_s.truncate(150),
            status: I18n.t("bot_roles.audit.#{key_status(revoked_at, expires_at)}"),
          )
        end
    [I18n.t("bot_roles.audit.keys", count:), *list].join("\n")
  end

  private

  def keys
    ApiKey.where(created_by_id: @grant.user_id, created_at: @grant.created_at..@through)
  end

  def count
    @count ||= keys.count
  end

  def key_status(revoked_at, expires_at)
    if revoked_at
      "revoked"
    elsif expires_at && expires_at <= @through
      "expired"
    else
      "active"
    end
  end
end
