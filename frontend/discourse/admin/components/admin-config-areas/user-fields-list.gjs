import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import AdminUserFieldItem from "discourse/admin/components/admin-user-field-item";
import UserField from "discourse/admin/models/user-field";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import { i18n } from "discourse-i18n";
import DialogService from "discourse/dialog-holder/services/dialog";
import ToastsService from "discourse/float-kit/services/toasts";
import AdminUserFieldsService from "discourse/admin/services/admin-user-fields";

// TODO (ui-kit-reorderable-list-cleanup) delete this file once
// `enable_new_reordering_controls` ships; `user-fields-list-reorderable.gjs` replaces it.
export default class AdminConfigAreasUserFieldsList extends Component {
  @service(() => DialogService) dialog;
  @service(() => ToastsService) toasts;
  @service(() => AdminUserFieldsService) adminUserFields;

  /** @type {any} */
  fieldTypes = UserField.fieldTypes();

  get fields() {
    return this.adminUserFields.userFields;
  }

  get sortedFields() {
    return this.adminUserFields.sortedUserFields;
  }

  @action
  moveUp(field) {
    const idx = this.sortedFields.indexOf(field);
    if (idx) {
      const prev = this.sortedFields[idx - 1];
      const prevPos = prev.get("position");

      prev.update({ position: field.get("position") });
      field.update({ position: prevPos });
    }
  }

  @action
  moveDown(field) {
    const idx = this.sortedFields.indexOf(field);
    if (idx > -1) {
      const next = this.sortedFields[idx + 1];
      const nextPos = next.get("position");

      next.update({ position: field.get("position") });
      field.update({ position: nextPos });
    }
  }

  @action
  destroyField(field) {
    this.dialog.deleteConfirm({
      title: i18n("admin.user_fields.delete_confirm"),
      didConfirm: () => {
        this.#deleteField(field);
      },
    });
  }

  async #deleteField(field) {
    try {
      await field.destroyRecord();
      removeValueFromArray(this.fields, field);
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n("admin.config_areas.user_fields.delete_successful"),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <div class="container admin-user_fields">
      {{#if this.fields}}
        <table class="d-table user-fields">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__header-cell">{{i18n
                  "admin.config_areas.user_fields.field"
                }}</th>
              <th class="d-table__header-cell">{{i18n
                  "admin.config_areas.user_fields.type"
                }}</th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.sortedFields as |field|}}
              <AdminUserFieldItem
                @destroyAction={{this.destroyField}}
                @fieldTypes={{this.fieldTypes}}
                @moveDownAction={{this.moveDown}}
                @moveUpAction={{this.moveUp}}
                @userField={{field}}
              />
            {{/each}}
          </tbody>
        </table>
      {{else}}
        <AdminConfigAreaEmptyList
          @ctaClass="admin-user_fields__add-emoji"
          @ctaLabel="admin.user_fields.add"
          @ctaRoute="adminUserFields.new"
          @emptyLabel="admin.user_fields.no_user_fields"
        />
      {{/if}}
    </div>
  </template>
}
