import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DAccessControl from "discourse/ui-kit/d-access-control";
import { i18n } from "discourse-i18n";

async function evaluateAclModification(aclTarget, acl) {
  try {
    await ajax("/access-control/evaluate.json", {
      type: "POST",
      contentType: "application/json",
      data: JSON.stringify({
        target_type: aclTarget.type,
        target_id: aclTarget.id,
        new_acl: acl,
      }),
    });
  } catch (error) {
    const response = error.jqXHR?.responseJSON;
    if (response?.extras?.current_user_will_lose_permission) {
      return {
        message: response.errors[0],
        permissions: response.extras.loss_warning_permissions,
      };
    }
    throw error;
  }
}

export default class DAccessControlField extends Component {
  @service site;
  @service dialog;

  get name() {
    return this.args.name ?? "acl";
  }

  @action
  async validateAccess(name, value, { addError, preventSubmit }) {
    const acl = value ?? [];

    if (this.args.mustHavePermissions) {
      if (
        !acl.some((entry) =>
          this.args.mustHavePermissions.includes(entry.permission)
        )
      ) {
        addError(name, {
          title: this.args.title,
          message: i18n("access_control.manage.required_permission_not_added", {
            permission: this.args.mustHavePermissions.join(", "),
            typeName: this.args.aclTarget.name,
          }),
        });
      }
    }

    if (
      this.args.aclTarget.id &&
      !this.args.isNew &&
      this.args.requireOwner !== false &&
      !acl.some(
        (entry) => entry.type === "user" && entry.permission === "owner"
      )
    ) {
      addError(name, {
        title: this.args.title,
        message: i18n("access_control.manage.owner_required", {
          typeName: this.args.aclTarget.name,
        }),
      });
    }

    let warning;
    try {
      warning = await evaluateAclModification(this.args.aclTarget, acl);
    } catch {
      addError(name, {
        title: this.args.title,
        message: i18n("generic_error"),
      });
      return;
    }

    if (warning) {
      const confirmed = await this.dialog.confirm({ message: warning.message });
      if (!confirmed) {
        preventSubmit();
        return;
      }

      this.args.onAccessLossConfirmed?.({
        permissions: warning.permissions ?? [],
      });
    }
  }

  @action
  changeAcl(field, value) {
    if (this.args.onChange) {
      this.args.onChange(value);
    } else {
      field.set(value);
    }
  }

  <template>
    <@form.Field
      @description={{@description}}
      @format="max"
      @name={{this.name}}
      @onSet={{@onSet}}
      @showOptional={{@showOptional}}
      @title={{@title}}
      @type="custom"
      @validate={{this.validateAccess}}
      @validation={{@validation}}
      as |field|
    >
      <field.Control>
        <DAccessControl
          @acl={{field.value}}
          @aclTarget={{@aclTarget}}
          @canManageOwners={{@canManageOwners}}
          @groups={{this.site.groups}}
          @isNew={{@isNew}}
          @onChange={{fn this.changeAcl field}}
          @transformPermissionOptions={{@transformPermissionOptions}}
        />
      </field.Control>
    </@form.Field>
  </template>
}
