import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ScreenedIpAddressForm from "discourse/admin/components/screened-ip-address-form";
import ScreenedIpAddress from "discourse/admin/models/screened-ip-address";
import { removeValueFromArray } from "discourse/lib/array-tools";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DTextField from "discourse/ui-kit/d-text-field";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class AdminScreenedIpAddresses extends Component {
  @service dialog;

  @tracked loading = false;

  /** @type {string | null} */
  @tracked savedIpAddress = null;
  @autoTrackedArray model;

  #filter = tracked(null);

  constructor() {
    super(...arguments);
    this.#load();
  }

  get filter() {
    return this.#filter.value;
  }

  set filter(value) {
    this.#filter.value = value;
    discourseDebounce(this, this.#load, INPUT_DELAY);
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

  async #load() {
    this.loading = true;

    try {
      this.model = await ScreenedIpAddress.findAll(this.filter);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.staff_action_logs.sub_pages.screened_ips.header_description"
      }}
    />

    <div class="screened-ip-controls">
      <div class="filter-screened-ip-address inline-form">
        <DTextField
          class="ip-address-input"
          @autocapitalize="off"
          @autocorrect="off"
          @placeholderKey="admin.logs.screened_ips.form.filter"
          @value={{this.filter}}
        />
        <DPageHeaderActions>
          <:default as |actions|>
            <actions.Default
              @action={{this.exportScreenedIpList}}
              @icon="download"
              @label="admin.export_csv.button_text"
              @title="admin.export_csv.button_title.screened_ip"
            />
          </:default>
          <:inPlace>
            <DButton
              class="btn-default"
              @action={{this.exportScreenedIpList}}
              @icon="download"
              @label="admin.export_csv.button_text"
              @title="admin.export_csv.button_title.screened_ip"
            />
          </:inPlace>
        </DPageHeaderActions>
      </div>

      <ScreenedIpAddressForm @action={{this.recordAdded}} />
    </div>

    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.model.length}}
        <table class="admin-logs-table screened-ip-addresses grid">
          <thead class="heading-container">
            <th class="col heading first ip_address">{{i18n
                "admin.logs.ip_address"
              }}</th>
            <th class="col heading action">{{i18n "admin.logs.action"}}</th>
            <th class="col heading match_count">{{i18n
                "admin.logs.match_count"
              }}</th>
            <th class="col heading created_at">{{i18n
                "admin.logs.created_at"
              }}</th>
            <th class="col heading last_match_at">{{i18n
                "admin.logs.last_match_at"
              }}</th>
            <th class="col heading actions"></th>
          </thead>
          <tbody>
            {{#each this.model as |item|}}
              <tr class="admin-list-item">
                <td class="col first ip_address">
                  {{#if item.editing}}
                    <DTextField
                      @autofocus="autofocus"
                      @value={{item.ip_address}}
                    />
                  {{else}}
                    <a
                      class="inline-editable-field"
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
                <td class="col action">
                  {{#if item.isBlocked}}
                    {{dIcon "ban"}}
                  {{else}}
                    {{dIcon "check"}}
                  {{/if}}
                  {{item.actionName}}
                </td>
                <td class="col match_count">
                  <div class="label">{{i18n "admin.logs.match_count"}}</div>
                  {{item.match_count}}
                </td>
                <td class="col created_at">
                  <div class="label">{{i18n "admin.logs.created_at"}}</div>
                  {{dAgeWithTooltip item.created_at}}
                </td>
                <td class="col last_match_at">
                  {{#if item.last_match_at}}
                    <div class="label">{{i18n "admin.logs.last_match_at"}}</div>
                    {{dAgeWithTooltip item.last_match_at}}
                  {{/if}}
                </td>
                <td class="col actions">
                  {{#if item.editing}}
                    <DButton
                      class="btn-default"
                      @action={{fn this.save item}}
                      @label="admin.logs.save"
                    />
                    <DButton
                      class="btn-flat"
                      @action={{fn this.cancel item}}
                      @translatedLabel={{i18n "cancel"}}
                    />
                  {{else}}
                    <DButton
                      class="btn-default btn-danger"
                      @action={{fn this.destroyRecord item}}
                      @icon="trash-can"
                    />
                    <DButton
                      class="btn-default"
                      @action={{fn this.edit item}}
                      @icon="pencil"
                    />
                    {{#if item.isBlocked}}
                      <DButton
                        class="btn-default"
                        @action={{fn this.allow item}}
                        @icon="check"
                        @label="admin.logs.screened_ips.actions.do_nothing"
                      />
                    {{else}}
                      <DButton
                        class="btn-default"
                        @action={{fn this.block item}}
                        @icon="ban"
                        @label="admin.logs.screened_ips.actions.block"
                      />
                    {{/if}}
                  {{/if}}
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      {{else}}
        {{i18n "search.no_results"}}
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
