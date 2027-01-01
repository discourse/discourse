import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminSearchLogsFilters from "discourse/admin/components/admin-search-logs-filters";
import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";
import {
  DEFAULT_PERIOD,
  DEFAULT_SEARCH_TYPE,
  searchLogRange,
} from "discourse/admin/lib/search-logs";
import { ajax } from "discourse/lib/ajax";

/**
 * Logs & screening › Search logs in its feature tab: loads what today's route
 * loads, or a range of days, with its dates and search type in the tab's URL.
 */
export default class AdminFeatureSearchLogs extends Component {
  @tracked logs = null;
  @tracked loading = true;
  @tracked period = this.args.queryParams?.period ?? DEFAULT_PERIOD;
  @tracked startDate = this.args.queryParams?.startDate ?? null;
  @tracked endDate = this.args.queryParams?.endDate ?? null;
  @tracked
  searchType = this.args.queryParams?.searchType ?? DEFAULT_SEARCH_TYPE;

  #sequence = 0;

  @action
  async load() {
    // a slower earlier load must not overwrite a later filter's results
    const sequence = ++this.#sequence;
    this.loading = true;
    try {
      const logs = await ajax("/admin/logs/search_logs.json", {
        data: { ...searchLogRange(this), search_type: this.searchType },
      });
      if (sequence === this.#sequence) {
        this.logs = logs;
      }
    } catch (error) {
      if (sequence === this.#sequence) {
        // The ones it has are for the filters before.
        this.logs = null;
        throw error;
      }
    } finally {
      if (sequence === this.#sequence) {
        this.loading = false;
      }
    }
  }

  @action
  changeDates(reload, { period, startDate, endDate }) {
    this.period = period;
    this.startDate = startDate;
    this.endDate = endDate;
    this.args.onChangeQueryParams?.({
      period: period === DEFAULT_PERIOD || startDate ? null : period,
      startDate,
      endDate,
    });
    reload();
  }

  @action
  changeSearchType(reload, searchType) {
    this.searchType = searchType;
    this.args.onChangeQueryParams?.({
      searchType: searchType === DEFAULT_SEARCH_TYPE ? null : searchType,
    });
    reload();
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.logs}} as |reload|>
      <AdminSearchLogsList
        @endDate={{this.endDate}}
        @loading={{this.loading}}
        @logs={{this.logs}}
        @period={{this.period}}
        @startDate={{this.startDate}}
      >
        <:filters>
          <AdminSearchLogsFilters
            @endDate={{this.endDate}}
            @onChangeDates={{fn this.changeDates reload}}
            @onChangeSearchType={{fn this.changeSearchType reload}}
            @period={{this.period}}
            @searchType={{this.searchType}}
            @startDate={{this.startDate}}
          />
        </:filters>
      </AdminSearchLogsList>
    </AdminLoadedContent>
  </template>
}
