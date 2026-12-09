import BotRoleKeyAuditLink from "discourse/admin/components/bot-role-key-audit-link";
import {
  botRoleText as t,
  botRoleTimeframe,
  formatBotRoleDate,
} from "discourse/admin/lib/bot-roles";

export default <template>
  {{#if (eq @state.state "unmanaged")}}
    <div>{{t "unmanaged"}}</div>
  {{else if @state.granted_by}}
    <div>{{t
        "granted_by"
        username=@state.granted_by.username
        date=(formatBotRoleDate @state.granted_at)
      }}</div>
  {{/if}}
  {{#if (and @state.granted_at (not @state.granted_by))}}
    <div>{{t "granted_on" date=(formatBotRoleDate @state.granted_at)}}</div>
  {{/if}}
  {{#if @state.key_audit.count}}
    <BotRoleKeyAuditLink @audit={{@state.key_audit}}>
      {{t "created_keys" count=@state.key_audit.count}}
    </BotRoleKeyAuditLink>
  {{/if}}
  {{#if @state.pending}}
    <div>{{t
        "pending_detail"
        username=@state.pending.requested_by
        timeframe=(botRoleTimeframe
          @state.pending.timeframe @state.pending.role_expires_at
        )
        date=(formatBotRoleDate @state.pending.expires_at)
      }}</div>
  {{/if}}
</template>
