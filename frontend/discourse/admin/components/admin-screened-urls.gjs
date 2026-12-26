import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import ScreenedUrl from "discourse/admin/models/screened-url";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import { i18n } from "discourse-i18n";

export default class AdminScreenedUrls extends Component {
  @tracked loading = true;
  @tracked model = null;

  constructor() {
    super(...arguments);
    this.#load();
  }

  @action
  exportScreenedUrlList() {
    exportEntity("screened_url").then(outputExportResult);
  }

  async #load() {
    try {
      this.model = await ScreenedUrl.findAll();
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.staff_action_logs.sub_pages.screened_urls.header_description"
      }}
    />

    <DPageHeaderActions>
      <:default as |actions|>
        <actions.Default
          @action={{this.exportScreenedUrlList}}
          @icon="download"
          @label="admin.export_csv.button_text"
          @title="admin.export_csv.button_title.screened_url"
        />
      </:default>
      <:inPlace>
        <DButton
          class="btn-default"
          @action={{this.exportScreenedUrlList}}
          @icon="download"
          @label="admin.export_csv.button_text"
          @title="admin.export_csv.button_title.screened_url"
        />
        <br />
      </:inPlace>
    </DPageHeaderActions>

    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.model.length}}
        <table class="screened-urls grid">
          <thead>
            <th class="first domain">{{i18n
                "admin.logs.screened_urls.domain"
              }}</th>
            <th class="action">{{i18n "admin.logs.action"}}</th>
            <th class="match_count">{{i18n "admin.logs.match_count"}}</th>
            <th class="last_match_at">{{i18n "admin.logs.last_match_at"}}</th>
            <th class="created_at">{{i18n "admin.logs.created_at"}}</th>
          </thead>
          <tbody>
            {{#each this.model as |url|}}
              <tr class="admin-list-item">
                <td class="col first domain">
                  <div
                    class="overflow-ellipsis"
                    title={{url.domain}}
                  >{{url.domain}}</div>
                </td>
                <td class="col action">{{url.actionName}}</td>
                <td class="col match_count"><div class="label">{{i18n
                      "admin.logs.match_count"
                    }}</div>{{url.match_count}}</td>
                <td class="col last_match_at"><div class="label">{{i18n
                      "admin.logs.last_match_at"
                    }}</div>{{dAgeWithTooltip url.last_match_at}}</td>
                <td class="col created_at"><div class="label">{{i18n
                      "admin.logs.created_at"
                    }}</div>{{dAgeWithTooltip url.created_at}}</td>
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
