import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ScreenedIpAddressModal from "discourse/admin/components/modal/screened-ip-address";
import ScreenedIpAddress from "discourse/admin/models/screened-ip-address";
import DMenu from "discourse/float-kit/components/d-menu";
import { removeValueFromArray } from "discourse/lib/array-tools";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DTextField from "discourse/ui-kit/d-text-field";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Screened IP addresses: today's /admin/logs/screened_ip_addresses and the
// Logs & screening feature tab.
export default class AdminScreenedIpAddresses extends Component {
  @service dialog;
  @service modal;

  @tracked loading = false;

  /** @type {string | null} */
  @tracked savedIpAddress = null;
  @autoTrackedArray model;

  filter = "";
  #sequence = 0;

  constructor() {
    super(...arguments);
    this.#debouncedShow();
  }

  @action
  changeFilter(event) {
    this.filter = event.target.value;
    discourseDebounce(this, this.#debouncedShow, INPUT_DELAY);
  }

  @action
  resetFilter() {
    this.filter = "";
    discourseDebounce(this, this.#debouncedShow, INPUT_DELAY);
  }

  @action
  add() {
    this.modal.show(ScreenedIpAddressModal, {
      model: { onAdd: this.recordAdded },
    });
  }

  @action
  edit(record, event) {
    event?.preventDefault();
    if (!record.get("editing")) {
      this.savedIpAddress = record.get("ip_address");
    }
    record.set("editing", true);
  }

  @action
  editFromMenu(record, closeMenu) {
    closeMenu();
    this.edit(record);
  }

  @action
  allow(record) {
    record.set("action_name", "do_nothing");
    record.save();
  }

  @action
  block(record) {
    record.set("action_name", "block");
    record.save();
  }

  @action
  cancel(record) {
    const savedIpAddress = this.savedIpAddress;
    if (savedIpAddress && record.get("editing")) {
      record.set("ip_address", savedIpAddress);
    }
    record.set("editing", false);
  }

  @action
  save(record) {
    const wasEditing = record.get("editing");
    record.set("editing", false);
    record
      .save()
      .then(() => (this.savedIpAddress = null))
      .catch((e) => {
        if (e.jqXHR.responseJSON && e.jqXHR.responseJSON.errors) {
          this.dialog.alert(
            i18n("generic_error_with_reason", {
              error: e.jqXHR.responseJSON.errors.join(". "),
            })
          );
        } else {
          this.dialog.alert(i18n("generic_error"));
        }
        if (wasEditing) {
          record.set("editing", true);
        }
      });
  }

  @action
  async destroyRecord(record) {
    return this.dialog.yesNoConfirm({
      message: i18n("admin.logs.screened_ips.delete_confirm", {
        ip_address: record.get("ip_address"),
      }),
      didConfirm: async () => {
        try {
          const deleted = await record.destroy();
          if (deleted) {
            removeValueFromArray(this.model, record);
          } else {
            this.dialog.alert(i18n("generic_error"));
          }
        } catch (e) {
          this.dialog.alert(
            i18n("generic_error_with_reason", {
              error: `http: ${e.status} - ${e.body}`,
            })
          );
        }
      },
    });
  }

  @action
  recordAdded(arg) {
    this.model.unshift(arg);
  }

  @action
  exportScreenedIpList() {
    exportEntity("screened_ip").then(outputExportResult);
  }

  async #debouncedShow() {
    const sequence = ++this.#sequence;
    this.loading = true;

    try {
      const addresses = await ScreenedIpAddress.findAll(this.filter);
      // A slower, earlier search would replace the latest one's results.
      if (sequence === this.#sequence) {
        this.model = addresses;
      }
    } finally {
      if (sequence === this.#sequence) {
        this.loading = false;
      }
    }
  }

  <template>
    <DPageSubheader>
      <:actions as |actions|>
        <actions.Default
          class="screened-ip-export"
          @action={{this.exportScreenedIpList}}
          @icon="download"
          @label="admin.export_csv.button_text"
          @title="admin.export_csv.button_title.screened_ip"
        />
        <actions.Primary
          class="screened-ip-add"
          @action={{this.add}}
          @label="admin.logs.screened_ips.form.add"
        />
      </:actions>
    </DPageSubheader>

    <DFilterControls
      @array={{this.model}}
      @inputPlaceholder={{i18n "admin.logs.screened_ips.form.filter"}}
      @onResetFilters={{this.resetFilter}}
      @onTextFilterChange={{this.changeFilter}}
      @showNoResults={{false}}
    />

    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.model.length}}
        <table class="d-table screened-ip-addresses">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__header-cell ip_address">{{i18n
                  "admin.logs.ip_address"
                }}</th>
              <th class="d-table__header-cell action">{{i18n
                  "admin.logs.action"
                }}</th>
              <th class="d-table__header-cell match_count">{{i18n
                  "admin.logs.match_count"
                }}</th>
              <th class="d-table__header-cell created_at">{{i18n
                  "admin.logs.created_at"
                }}</th>
              <th class="d-table__header-cell last_match_at">{{i18n
                  "admin.logs.last_match_at"
                }}</th>
              <th class="d-table__header-cell"></th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.model as |item|}}
              <tr class="d-table__row admin-list-item">
                <td class="d-table__cell --overview ip_address">
                  {{#if item.editing}}
                    <DTextField
                      @autofocus="autofocus"
                      @value={{item.ip_address}}
                    />
                  {{else}}
                    <a
                      class="d-table__overview-name inline-editable-field"
                      href
                      {{on "click" (fn this.edit item)}}
                    >
                      {{#if item.isRange}}
                        <strong>{{item.ip_address}}</strong>
                      {{else}}
                        {{item.ip_address}}
                      {{/if}}
                    </a>
                  {{/if}}
                </td>
                <td class="d-table__cell --detail action">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.action"
                    }}</div>
                  <span>
                    {{dIcon (if item.isBlocked "ban" "check")}}
                    {{item.actionName}}
                  </span>
                </td>
                <td class="d-table__cell --detail match_count">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.match_count"
                    }}</div>
                  {{item.match_count}}
                </td>
                <td class="d-table__cell --detail created_at">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.created_at"
                    }}</div>
                  {{dAgeWithTooltip item.created_at}}
                </td>
                <td class="d-table__cell --detail last_match_at">
                  {{#if item.last_match_at}}
                    <div class="d-table__mobile-label">{{i18n
                        "admin.logs.last_match_at"
                      }}</div>
                    {{dAgeWithTooltip item.last_match_at}}
                  {{/if}}
                </td>
                <td class="d-table__cell --controls">
                  <div class="d-table__cell-actions">
                    {{#if item.editing}}
                      <DButton
                        class="btn-default btn-small screened-ip-save"
                        @action={{fn this.save item}}
                        @label="admin.logs.save"
                      />
                      <DButton
                        class="btn-flat btn-small"
                        @action={{fn this.cancel item}}
                        @translatedLabel={{i18n "cancel"}}
                      />
                    {{else}}
                      {{#if item.isBlocked}}
                        <DButton
                          class="btn-default btn-small"
                          @action={{fn this.allow item}}
                          @icon="check"
                          @label="admin.logs.screened_ips.actions.do_nothing"
                        />
                      {{else}}
                        <DButton
                          class="btn-default btn-small"
                          @action={{fn this.block item}}
                          @icon="ban"
                          @label="admin.logs.screened_ips.actions.block"
                        />
                      {{/if}}
                      <DMenu
                        class="btn-default btn-small screened-ip-menu"
                        @icon="ellipsis-vertical"
                        @identifier="screened-ip-menu"
                        @title={{i18n "more_options"}}
                      >
                        <:content as |menu|>
                          <DDropdownMenu as |dropdown|>
                            <dropdown.item>
                              <DButton
                                class="btn-transparent screened-ip-edit"
                                @action={{fn this.editFromMenu item menu.close}}
                                @icon="pencil"
                                @label="edit"
                              />
                            </dropdown.item>
                            <dropdown.item>
                              <DButton
                                class="btn-transparent --danger screened-ip-delete"
                                @action={{fn this.destroyRecord item}}
                                @icon="trash-can"
                                @label="delete"
                              />
                            </dropdown.item>
                          </DDropdownMenu>
                        </:content>
                      </DMenu>
                    {{/if}}
                  </div>
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      {{else}}
        <DEmptyState
          class="admin-screened-ip-addresses__empty"
          @icon="magnifying-glass"
          @identifier="admin-screened-ip-addresses-empty"
          @title={{i18n "search.no_results"}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
