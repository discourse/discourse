import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat, fn } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import GrantBotRole from "discourse/admin/components/modal/grant-bot-role";
import { revokeBotRole } from "discourse/admin/lib/bot-roles";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";

export default class BotRoleActions extends Component {
  @service modal;

  @tracked revoking = false;

  @action
  openModal(changing) {
    const {
      bot,
      role,
      activeKeys,
      oneTimeKeyVisible,
      returnTo,
      returnId,
      onUpdate,
    } = this.args;
    this.modal.show(GrantBotRole, {
      model: {
        bot,
        role,
        changing,
        state: changing ? this.args.state : undefined,
        activeKeys,
        oneTimeKeyVisible,
        returnTo,
        returnId,
        onUpdate,
      },
    });
  }

  @action
  async revoke() {
    if (this.revoking) {
      return;
    }
    this.revoking = true;
    try {
      await revokeBotRole(this.args.bot.id, this.args.role);
      await this.args.onUpdate();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.revoking = false;
    }
  }

  <template>
    {{#if @state.can_grant}}
      <DButton
        class="btn-default bot-role-actions__grant"
        data-role={{@role}}
        @action={{fn this.openModal false}}
        @icon="shield-halved"
        @label={{concat "admin.bot_roles.grant_button." @role}}
      />
    {{/if}}
    {{#if @state.can_change}}
      <DButton
        class="btn-default bot-role-actions__change"
        data-role={{@role}}
        @action={{fn this.openModal true}}
        @icon="clock"
        @label="admin.bot_roles.change"
      />
    {{/if}}
    {{#if @state.can_revoke}}
      <DButton
        class="btn-default bot-role-actions__revoke"
        data-role={{@role}}
        @action={{this.revoke}}
        @disabled={{this.revoking}}
        @icon="shield-halved"
        @isLoading={{this.revoking}}
        @label={{concat "admin.bot_roles.revoke." @role}}
      />
    {{/if}}
  </template>
}
