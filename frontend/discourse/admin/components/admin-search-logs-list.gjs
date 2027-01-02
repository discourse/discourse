import { LinkTo } from "@ember/routing";
import AdminSearchLogsFilters from "discourse/admin/components/admin-search-logs-filters";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

// Search terms with their dates and type filter: today's
// /admin/logs/search_logs and the Logs & screening feature tab.
const AdminSearchLogsList = <template>
  <AdminSearchLogsFilters
    @endDate={{@endDate}}
    @onChangeDates={{@onChangeDates}}
    @onChangeSearchType={{@onChangeSearchType}}
    @period={{@period}}
    @searchType={{@searchType}}
    @startDate={{@startDate}}
  />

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
</template>;

export default AdminSearchLogsList;
