import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ScreenedEmail from "discourse/admin/models/screened-email";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import { i18n } from "discourse-i18n";

export default class AdminScreenedEmails extends Component {
  @service currentUser;

  @tracked loading = true;
  @tracked model = null;

  constructor() {
    super(...arguments);
    this.#load();
  }

  get canExport() {
    return this.currentUser.can_see_emails && this.currentUser.can_see_ip;
  }

  @action
  clearBlock(row) {
    row.clearBlock().then(function () {
      // feeling lazy
      window.location.reload();
    });
  }

  @action
  exportScreenedEmailList() {
    exportEntity("screened_email").then(outputExportResult);
  }

  async #load() {
    try {
      this.model = await ScreenedEmail.findAll();
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.staff_action_logs.sub_pages.screened_emails.header_description"
      }}
    />

    <DPageHeaderActions>
      <:default as |actions|>
        {{#if this.canExport}}
          <actions.Default
            @action={{this.exportScreenedEmailList}}
            @icon="download"
            @label="admin.export_csv.button_text"
            @title="admin.export_csv.button_title.screened_email"
          />
        {{/if}}
      </:default>
      <:inPlace>
        {{#if this.canExport}}
          <DButton
            class="btn-default screened-email-export"
            @action={{this.exportScreenedEmailList}}
            @icon="download"
            @label="admin.export_csv.button_text"
            @title="admin.export_csv.button_title.screened_email"
          />
        {{/if}}

        <br />
      </:inPlace>
    </DPageHeaderActions>

    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.model.length}}

        <table class="screened-emails grid">
          <thead>
            <th class="first email">{{i18n
                "admin.logs.screened_emails.email"
              }}</th>
            <th class="action">{{i18n "admin.logs.action"}}</th>
            <th class="match_count">{{i18n "admin.logs.match_count"}}</th>
            <th class="last_match_at">{{i18n "admin.logs.last_match_at"}}</th>
            <th class="created_at">{{i18n "admin.logs.created_at"}}</th>
            {{#if this.currentUser.can_see_ip}}
              <th class="ip_address">{{i18n "admin.logs.ip_address"}}</th>
            {{/if}}
            <th class="action"></th>
          </thead>
          <tbody>
            {{#each this.model as |item|}}
              <tr class="admin-list-item">
                <td class="col first email">
                  <div
                    class="overflow-ellipsis"
                    title={{item.email}}
                  >{{item.email}}</div>
                </td>
                <td class="action">{{item.actionName}}</td>
                <td class="match_count"><div class="label">{{i18n
                      "admin.logs.match_count"
                    }}</div>{{item.match_count}}</td>
                <td class="last_match_at"><div class="label">{{i18n
                      "admin.logs.last_match_at"
                    }}</div>{{dAgeWithTooltip item.last_match_at}}</td>
                <td class="created_at"><div class="label">{{i18n
                      "admin.logs.created_at"
                    }}</div>{{dAgeWithTooltip item.created_at}}</td>
                {{#if this.currentUser.can_see_ip}}
                  <td class="ip_address">{{item.ip_address}}</td>
                {{/if}}
                <td class="action">
                  <DButton
                    @action={{fn this.clearBlock item}}
                    @icon="check"
                    @label="admin.logs.screened_emails.actions.allow"
                  />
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
