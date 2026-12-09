import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { BOT_ROLES, formatBotRoleDate } from "discourse/admin/lib/bot-roles";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { externalAgentText as t } from "../../lib/external-ai-agent.js";

export default class AiExternalAgentDisconnect extends Component {
  @tracked disconnecting = false;

  formData = {
    revoke_api_keys: false,
    revoke_roles: true,
    cancel_pending_admin: true,
  };

  get managedRoles() {
    const roles = this.args.model.botRoles;
    return BOT_ROLES.filter((role) => roles?.[role].can_revoke);
  }

  get revokeRolesTitle() {
    const role = this.managedRoles.length === 2 ? "both" : this.managedRoles[0];
    return t(`disconnect_roles.${role}`);
  }

  get revokeRolesDescription() {
    if (this.managedRoles.length !== 1) {
      return;
    }
    const role = this.managedRoles[0];
    const { expires_at: expiresAt, overdue } = this.args.model.botRoles[role];
    if (expiresAt && !overdue) {
      return t(`disconnect_roles.until.${role}`, {
        username: this.args.model.username,
        date: formatBotRoleDate(expiresAt),
      });
    }
  }

  get pendingAdminCancellationTitle() {
    if (this.args.model.pendingAdminConfirmation) {
      return t("cancel_pending_admin");
    }
    if (this.args.model.unfinishedAdminVerification) {
      return t("cancel_unfinished_admin_verification");
    }
  }

  @action
  async submit(data) {
    this.disconnecting = true;
    try {
      await this.args.model.onDisconnect(
        data.revoke_api_keys,
        this.managedRoles.length > 0 && data.revoke_roles,
        this.pendingAdminCancellationTitle
          ? data.cancel_pending_admin
          : undefined
      );
    } catch (error) {
      popupAjaxError(error);
      return;
    } finally {
      this.disconnecting = false;
    }
    this.args.closeModal();
  }

  <template>
    <DModal
      class="ai-external-agent-disconnect"
      @closeModal={{@closeModal}}
      @title={{t "disconnect"}}
    >
      <:body>
        <p>{{if
            @model.count
            (t "disconnect_confirm_with_keys")
            (t "disconnect_confirm")
          }}</p>
        <Form @data={{this.formData}} @onSubmit={{this.submit}} as |form|>
          {{#if @model.count}}
            <form.Field
              @name="revoke_api_keys"
              @title={{t "revoke_keys" count=@model.count}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>
          {{/if}}
          {{#if this.managedRoles.length}}
            <form.Field
              @description={{this.revokeRolesDescription}}
              @name="revoke_roles"
              @title={{this.revokeRolesTitle}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>
          {{/if}}
          {{#if this.pendingAdminCancellationTitle}}
            <form.Field
              @name="cancel_pending_admin"
              @title={{this.pendingAdminCancellationTitle}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>
          {{/if}}
          <form.Actions>
            <form.Button
              class="btn-danger"
              type="submit"
              @isLoading={{this.disconnecting}}
              @label="discourse_ai.ai_agent.external.disconnect"
            />
            <DModalCancel @close={{@closeModal}} />
          </form.Actions>
        </Form>
      </:body>
    </DModal>
  </template>
}
