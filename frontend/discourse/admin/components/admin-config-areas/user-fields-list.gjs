import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import AdminUserFieldItem from "discourse/admin/components/admin-user-field-item";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import UserField from "discourse/admin/models/user-field";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import { i18n } from "discourse-i18n";

// TODO (ui-kit-reorderable-list-cleanup) delete this file once
// `enable_new_reordering_controls` ships; `user-fields-list-reorderable.gjs` replaces it.
export default class AdminConfigAreasUserFieldsList extends Component {
  @service dialog;
  @service toasts;
  @service adminUserFields;
  @service siteSettings;

  /** @type {any} */
  fieldTypes = UserField.fieldTypes();

  get newRoute() {
    return adminPageRoute("adminUserFields.new", [], this.siteSettings).route;
  }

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
          @ctaRoute={{this.newRoute}}
          @emptyLabel="admin.user_fields.no_user_fields"
        />
      {{/if}}
    </div>
  </template>
}
