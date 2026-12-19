import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ScreenedEmail from "discourse/admin/models/screened-email";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import { i18n } from "discourse-i18n";

// Screened emails: today's /admin/logs/screened_emails and the Logs &
// screening feature tab.
export default class AdminScreenedEmails extends Component {
  @service currentUser;

  @tracked loading = true;
  @tracked model = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.model = await ScreenedEmail.findAll();
    } finally {
      this.loading = false;
    }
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

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.staff_action_logs.sub_pages.screened_emails.header_description"
      }}
    >
      <:actions as |actions|>
        {{#if this.currentUser.can_see_emails}}
          {{#if this.currentUser.can_see_ip}}
            <actions.Default
              class="screened-email-export"
              @action={{this.exportScreenedEmailList}}
              @icon="download"
              @label="admin.export_csv.button_text"
              @title="admin.export_csv.button_title.screened_email"
            />
          {{/if}}
        {{/if}}
      </:actions>
    </DPageSubheader>

    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.model.length}}

        <table class="d-table screened-emails">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__header-cell email">{{i18n
                  "admin.logs.screened_emails.email"
                }}</th>
              <th class="d-table__header-cell action">{{i18n
                  "admin.logs.action"
                }}</th>
              <th class="d-table__header-cell match_count">{{i18n
                  "admin.logs.match_count"
                }}</th>
              <th class="d-table__header-cell last_match_at">{{i18n
                  "admin.logs.last_match_at"
                }}</th>
              <th class="d-table__header-cell created_at">{{i18n
                  "admin.logs.created_at"
                }}</th>
              {{#if this.currentUser.can_see_ip}}
                <th class="d-table__header-cell ip_address">{{i18n
                    "admin.logs.ip_address"
                  }}</th>
              {{/if}}
              <th class="d-table__header-cell"></th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.model as |item|}}
              <tr class="d-table__row admin-list-item">
                <td class="d-table__cell --overview email">
                  <div class="d-table__overview-name">{{item.email}}</div>
                </td>
                <td class="d-table__cell --detail action">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.action"
                    }}</div>
                  {{item.actionName}}
                </td>
                <td class="d-table__cell --detail match_count">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.match_count"
                    }}</div>
                  {{item.match_count}}
                </td>
                <td class="d-table__cell --detail last_match_at">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.last_match_at"
                    }}</div>
                  {{dAgeWithTooltip item.last_match_at}}
                </td>
                <td class="d-table__cell --detail created_at">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.created_at"
                    }}</div>
                  {{dAgeWithTooltip item.created_at}}
                </td>
                {{#if this.currentUser.can_see_ip}}
                  <td class="d-table__cell --detail ip_address">
                    <div class="d-table__mobile-label">{{i18n
                        "admin.logs.ip_address"
                      }}</div>
                    {{item.ip_address}}
                  </td>
                {{/if}}
                <td class="d-table__cell --controls">
                  <div class="d-table__cell-actions">
                    <DButton
                      class="btn-default btn-small"
                      @action={{fn this.clearBlock item}}
                      @icon="check"
                      @label="admin.logs.screened_emails.actions.allow"
                    />
                  </div>
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>

      {{else}}
        <DEmptyState
          class="admin-screened-emails__empty"
          @icon="magnifying-glass"
          @identifier="admin-screened-emails-empty"
          @title={{i18n "search.no_results"}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
