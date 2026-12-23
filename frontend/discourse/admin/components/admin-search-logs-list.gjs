import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import PeriodChooser from "discourse/select-kit/components/period-chooser";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";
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
    <div class="admin-title search-logs-title">
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelectPeriod @onChange={{@onChangePeriod}} @value={{@period}} />
        <DSelect
          class="search-logs-filter"
          @clearMode="never"
          @onChange={{@onChangeSearchType}}
          @options={{this.searchTypeOptions}}
          @texts={{hash ariaLabel=(i18n "admin.logs.search_logs.search_type")}}
          @value={{@searchType}}
          @variant="static"
        />
      {{else}}
        <PeriodChooser @onChange={{@onChangePeriod}} @period={{@period}} />
        <ComboBox
          class="search-logs-filter"
          @content={{this.searchTypeOptions}}
          @onChange={{@onChangeSearchType}}
          @value={{@searchType}}
        />
      {{/if}}
    </div>

    <DConditionalLoadingSpinner @condition={{@loading}}>
      {{#if @logs.length}}

        <table class="d-table search-logs-list">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__header-cell term">{{i18n
                  "admin.logs.search_logs.term"
                }}</th>
              <th class="d-table__header-cell">{{i18n
                  "admin.logs.search_logs.searches"
                }}</th>
              <th class="d-table__header-cell">{{i18n
                  "admin.logs.search_logs.click_through_rate"
                }}</th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each @logs as |item|}}
              <tr class="d-table__row admin-list-item">
                <td class="d-table__cell --overview term">
                  <LinkTo
                    class="d-table__overview-name"
                    @query={{hash term=item.term period=@period}}
                    @route="adminSearchLogs.term"
                  >
                    {{item.term}}
                  </LinkTo>
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.search_logs.searches"
                    }}</div>
                  {{item.searches}}
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.logs.search_logs.click_through_rate"
                    }}</div>
                  {{item.ctr}}%
                </td>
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
