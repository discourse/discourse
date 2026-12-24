import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import {
  canRevert,
  loadSettingChanges,
} from "discourse/admin/lib/admin-setting-changes";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import { i18n } from "discourse-i18n";

/**
 * Changes whose setting name, key or place contain the filter.
 *
 * @param {Array<object>} changes
 * @param {string} [filter]
 */
export function filterSettingChanges(changes, filter = "") {
  const term = filter.trim().toLowerCase();
  if (!term) {
    return changes;
  }
  return changes.filter((change) =>
    [change.settingName, change.subject, change.settingPlace].some((text) =>
      text?.toLowerCase().includes(term)
    )
  );
}

export default class AdminRecentChanges extends Component {
  @service adminFeatureToggles;
  @service toasts;

  @tracked changes = null;
  @tracked filter = "";

  updateFilter = (event) => (this.filter = event.target.value);

  clearFilter = () => (this.filter = "");

  revert = async (change) => {
    try {
      await ajax(`/admin/site_settings/${change.subject}`, {
        type: "PUT",
        data: { [change.subject]: change.previous_value ?? "" },
      });
      this.adminFeatureToggles.saved(change.subject, change.previous_value);
      this.adminFeatureToggles.recheckSetup();
      this.toasts.success({
        data: {
          message: i18n("admin.new_navigation.recent_changes.reverted", {
            setting: change.settingName,
          }),
        },
      });
      await this.load();
    } catch (error) {
      popupAjaxError(error);
    }
  };

  get filteredChanges() {
    return filterSettingChanges(this.changes, this.filter);
  }

  @action
  async load() {
    this.changes = await loadSettingChanges();
  }

  <template>
    <div class="admin-recent-changes__content">
      <DFilterControls
        @inputPlaceholder={{i18n
          "admin.new_navigation.recent_changes.filter_placeholder"
        }}
        @onResetFilters={{this.clearFilter}}
        @onTextFilterChange={{this.updateFilter}}
        @showNoResults={{false}}
      />
      <AdminLoadedContent @load={{this.load}} @loaded={{this.changes}}>
        {{#if this.filteredChanges.length}}
          <table class="d-table admin-recent-changes__table">
            <thead class="d-table__header">
              <tr class="d-table__row">
                <th class="d-table__header-cell">{{i18n
                    "admin.new_navigation.recent_changes.setting"
                  }}</th>
                <th class="d-table__header-cell">{{i18n
                    "admin.new_navigation.recent_changes.change"
                  }}</th>
                <th class="d-table__header-cell">{{i18n
                    "admin.new_navigation.recent_changes.by"
                  }}</th>
                <th class="d-table__header-cell">{{i18n
                    "admin.new_navigation.recent_changes.when"
                  }}</th>
                <th class="d-table__header-cell"></th>
              </tr>
            </thead>
            <tbody class="d-table__body">
              {{#each this.filteredChanges as |change|}}
                <tr class="d-table__row" data-change-id={{change.id}}>
                  <td class="d-table__cell --overview" title={{change.subject}}>
                    {{change.settingName}}
                    {{#if change.settingPlace}}
                      <div
                        class="admin-recent-changes__place"
                      >{{change.settingPlace}}</div>
                    {{/if}}
                  </td>
                  <td
                    class="d-table__cell --detail admin-recent-changes__values"
                  >
                    <del>{{change.previous_value}}</del>
                    →
                    <ins>{{change.new_value}}</ins>
                  </td>
                  <td
                    class="d-table__cell --detail"
                  >{{change.acting_user.username}}</td>
                  <td class="d-table__cell --detail">{{dFormatDate
                      change.created_at
                      leaveAgo="true"
                    }}</td>
                  <td class="d-table__cell --controls">
                    {{#if (canRevert change)}}
                      <DButton
                        class="btn-default btn-small admin-recent-changes__revert"
                        @action={{fn this.revert change}}
                        @label="admin.new_navigation.recent_changes.revert"
                      />
                    {{/if}}
                  </td>
                </tr>
              {{/each}}
            </tbody>
          </table>
        {{else}}
          <DEmptyState
            class="admin-recent-changes__empty"
            @icon="clock-rotate-left"
            @identifier="admin-recent-changes-empty"
            @title={{i18n "admin.new_navigation.recent_changes.empty"}}
          />
        {{/if}}
      </AdminLoadedContent>
    </div>
  </template>
}
