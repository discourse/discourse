# frozen_string_literal: true

class BotRoleStateSerializer < ApplicationSerializer
  attributes :admin, :moderator

  def admin
    role_state("admin")
  end

  def moderator
    role_state("moderator")
  end

  private

  def pending_admin
    @options.fetch(:pending_admin) { BotAdminConfirmation.pending_for(object) }
  end

  def role_state(role)
    grants = @grants ||= object.bot_role_grants.to_a
    flag = object.public_send("#{role}?")
    grant = grants.find { |item| item.role == role } if flag
    state = { state: grant ? "managed" : flag ? "unmanaged" : "absent" }
    if grant
      granter = grant.granted_by
      state.merge!(
        timeframe: grant.timeframe,
        overdue: !!grant.due?,
        expires_at: grant.expires_at,
        granted_at: grant.created_at,
        granted_by: granter && { id: granter.id, username: granter.username },
      )
    end
    if role == "admin"
      key_audit =
        if grant
          BotRoleGrant::KeyAudit.new(grant, through: Time.current).summary
        else
          BotRoleGrant::KeyAudit.last_for(object)
        end
      state[:key_audit] = key_audit if key_audit
    end
    state.merge(
      pending: (pending_admin if role == "admin"),
      can_grant: scope.can_grant_bot_role?(object, role, grants:),
      can_change: scope.can_change_bot_role?(object, role, grants:),
      can_revoke: scope.can_revoke_bot_role?(object, role, grants:),
    )
  end
end
