import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import ScreenedUrl from "discourse/admin/models/screened-url";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import { i18n } from "discourse-i18n";

// Screened URLs: today's /admin/logs/screened_urls and the Logs & screening
// feature tab.
export default class AdminScreenedUrls extends Component {
  @tracked loading = true;
  @tracked model = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.model = await ScreenedUrl.findAll();
    } finally {
      this.loading = false;
    }
  }

  @action
  exportScreenedUrlList() {
    exportEntity("screened_url").then(outputExportResult);
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.staff_action_logs.sub_pages.screened_urls.header_description"
      }}
    >
      <:actions as |actions|>
        <actions.Default
          class="screened-url-export"
          @action={{this.exportScreenedUrlList}}
          @icon="download"
          @label="admin.export_csv.button_text"
          @title="admin.export_csv.button_title.screened_url"
        />
      </:actions>
    </DPageSubheader>

    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.model.length}}
        <table class="d-table screened-urls">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__header-cell domain">{{i18n
                  "admin.logs.screened_urls.domain"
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
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.model as |url|}}
              <tr class="d-table__row admin-list-item">
                <td class="d-table__cell --overview domain">
                  <div class="d-table__overview-name">{{url.domain}}</div>
                </td>
                <td class="d-table__cell --detail action">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.action"
                    }}</div>
                  {{url.actionName}}
                </td>
                <td class="d-table__cell --detail match_count">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.match_count"
                    }}</div>
                  {{url.match_count}}
                </td>
                <td class="d-table__cell --detail last_match_at">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.last_match_at"
                    }}</div>
                  {{dAgeWithTooltip url.last_match_at}}
                </td>
                <td class="d-table__cell --detail created_at">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.created_at"
                    }}</div>
                  {{dAgeWithTooltip url.created_at}}
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      {{else}}
        <DEmptyState
          class="admin-screened-urls__empty"
          @icon="magnifying-glass"
          @identifier="admin-screened-urls-empty"
          @title={{i18n "search.no_results"}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
