import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import PeriodChooser from "discourse/select-kit/components/period-chooser";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

// Search terms with their period and type filters: today's
// /admin/logs/search_logs and the Logs & screening feature tab.
export default class AdminSearchLogsList extends Component {
  @service siteSettings;

  get searchTypeOptions() {
    return [
      {
        id: "all",
        name: i18n("admin.logs.search_logs.types.all_search_types"),
      },
      {
        id: "non_staff_only",
        name: i18n("admin.logs.search_logs.types.non_staff_only"),
      },
      ...(this.siteSettings.improved_crawler_detection
        ? [
            {
              id: "human_only",
              name: i18n("admin.logs.search_logs.types.human_only"),
            },
          ]
        : []),
      { id: "header", name: i18n("admin.logs.search_logs.types.header") },
      {
        id: "full_page",
        name: i18n("admin.logs.search_logs.types.full_page"),
      },
    ];
  }

  <template>
    <div class="admin-title">
      <PeriodChooser @onChange={{@onChangePeriod}} @period={{@period}} />
      <ComboBox
        class="search-logs-filter"
        @content={{this.searchTypeOptions}}
        @onChange={{@onChangeSearchType}}
        @value={{@searchType}}
      />
    </div>

    <DConditionalLoadingSpinner @condition={{@loading}}>
      {{#if @logs.length}}

        <table class="search-logs-list grid">
          <thead>
            <th class="col heading term">{{i18n
                "admin.logs.search_logs.term"
              }}</th>
            <th class="col heading">{{i18n
                "admin.logs.search_logs.searches"
              }}</th>
            <th class="col heading">{{i18n
                "admin.logs.search_logs.click_through_rate"
              }}</th>
          </thead>
          <tbody>
            {{#each @logs as |item|}}
              <tr class="admin-list-item">
                <td class="col term">
                  <LinkTo
                    class="test"
                    @query={{hash term=item.term period=@period}}
                    @route="adminSearchLogs.term"
                  >
                    {{item.term}}
                  </LinkTo>
                </td>
                <td class="col"><div class="label">{{i18n
                      "admin.logs.search_logs.searches"
                    }}</div>{{item.searches}}</td>
                <td class="col"><div class="label">{{i18n
                      "admin.logs.search_logs.click_through_rate"
                    }}</div>{{item.ctr}}%</td>
              </tr>
            {{/each}}
          </tbody>
        </table>

      {{else}}
        <DEmptyState
          class="admin-search-logs__empty"
          @icon="magnifying-glass"
          @identifier="admin-search-logs-empty"
          @title={{i18n "search.no_results"}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
