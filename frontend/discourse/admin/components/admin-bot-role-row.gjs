import { concat } from "@ember/helper";
import BotRoleActions from "discourse/admin/components/bot-role-actions";
import BotRoleDetails from "discourse/admin/components/bot-role-details";
import {
  botRoleText as t,
  botRoleUntil,
  formatBotRoleDate,
} from "discourse/admin/lib/bot-roles";
import i18nYesNo from "discourse/helpers/i18n-yes-no";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="display-row admin-bot-role" data-role={{@role}}>
    <div class="field">{{i18n (concat "admin.user." @role)}}</div>
    <div class="value">
      {{i18nYesNo (not (eq @state.state "absent"))}}
      {{#if @state.overdue}}
        <div class="admin-user__permission-help">{{t
            "expired"
            date=(formatBotRoleDate @state.expires_at)
          }}</div>
      {{else if (eq @state.state "managed")}}
        <div class="admin-user__permission-help">{{botRoleUntil
            @state.expires_at
          }}</div>
      {{/if}}
      {{#if @state.pending}}
        <div class="admin-user__permission-help">{{t "pending"}}</div>
      {{/if}}
    </div>
    <div class="controls">
      {{#if (or @state.can_grant @state.can_change @state.can_revoke)}}
        <div class="admin-bot-role__actions">
          <BotRoleActions
            @activeKeys={{@bot.api_key_count}}
            @bot={{@bot}}
            @onUpdate={{@onUpdate}}
            @role={{@role}}
            @state={{@state}}
          />
        </div>
      {{/if}}
      {{#if (and @blocked (eq @state.state "absent"))}}
        <div class="admin-user__permission-help">{{t "unmanaged_blocked"}}</div>
      {{else if
        (or
          @state.pending
          @state.granted_at
          @state.key_audit.count
          (eq @state.state "unmanaged")
        )
      }}
        <div class="admin-user__permission-help"><BotRoleDetails
            @state={{@state}}
          /></div>
      {{/if}}
    </div>
  </div>
</template>
