import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import PeriodChooser from "discourse/select-kit/components/period-chooser";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";
import { i18n } from "discourse-i18n";

// Search terms with their period and search type filters, or with the `filters`
// block instead. The caller owns the filters and loads `@logs` for them; a
// term's page opens with the same ones (`@period`, `@startDate`, `@endDate`).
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
    {{#if (has-block "filters")}}
      {{yield to="filters"}}
    {{else}}
      <div class="admin-title search-logs-title">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectPeriod @onChange={{@onChangePeriod}} @value={{@period}} />
          <DSelect
            class="search-logs-filter"
            @clearMode="never"
            @onChange={{@onChangeSearchType}}
            @options={{this.searchTypeOptions}}
            @texts={{hash
              ariaLabel=(i18n "admin.logs.search_logs.search_type")
            }}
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
    {{/if}}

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
                    @query={{hash
                      term=item.term
                      period=@period
                      startDate=@startDate
                      endDate=@endDate
                    }}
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
        {{i18n "search.no_results"}}
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
