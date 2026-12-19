import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";
import { DEFAULT_PERIOD } from "discourse/admin/lib/search-logs";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const DEFAULT_SEARCH_TYPE = "all";

/**
 * Logs & screening › Search logs in its feature tab: loads what today's route
 * loads, with its period and search type in the tab's URL under today's
 * names.
 */
export default class AdminFeatureSearchLogs extends Component {
  @tracked logs = null;
  @tracked loading = true;
  @tracked period = this.args.queryParams?.period ?? DEFAULT_PERIOD;
  @tracked
  searchType = this.args.queryParams?.searchType ?? DEFAULT_SEARCH_TYPE;

  #sequence = 0;

  constructor() {
    super(...arguments);
    this.#load();
  }

  @action
  changePeriod(period) {
    this.period = period;
    this.args.onChangeQueryParams?.({
      period: period === DEFAULT_PERIOD ? null : period,
    });
    this.#load();
  }

  @action
  changeSearchType(searchType) {
    this.searchType = searchType;
    this.args.onChangeQueryParams?.({
      searchType: searchType === DEFAULT_SEARCH_TYPE ? null : searchType,
    });
    this.#load();
  }

  async #load() {
    // a slower earlier load must not overwrite a later filter's results
    const sequence = ++this.#sequence;
    this.loading = true;
    try {
      const logs = await ajax("/admin/logs/search_logs.json", {
        data: { period: this.period, search_type: this.searchType },
      });
      if (sequence === this.#sequence) {
        this.logs = logs;
      }
    } catch (error) {
      popupAjaxError(error);
    } finally {
      if (sequence === this.#sequence) {
        this.loading = false;
      }
    }
  }

  <template>
    <AdminSearchLogsList
      @loading={{this.loading}}
      @logs={{this.logs}}
      @onChangePeriod={{this.changePeriod}}
      @onChangeSearchType={{this.changeSearchType}}
      @period={{this.period}}
      @searchType={{this.searchType}}
    />
  </template>
}
