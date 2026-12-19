import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";
import { DEFAULT_PERIOD } from "discourse/admin/lib/search-logs";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const DEFAULT_SEARCH_TYPE = "all";

// Spike: Logs & screening › Search logs is today's search logs list; its
// period and search type live in the tab's URL, as on today's page.
export default class AdminFeatureSearchLogs extends Component {
  @tracked logs = null;
  @tracked loading = true;
  @tracked period = this.args.queryParams?.period ?? DEFAULT_PERIOD;
  @tracked
  searchType = this.args.queryParams?.searchType ?? DEFAULT_SEARCH_TYPE;

  #sequence = 0;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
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

  @action
  changePeriod(period) {
    this.period = period;
    this.args.onChangeQueryParams?.({
      period: period === DEFAULT_PERIOD ? null : period,
    });
    this.load();
  }

  @action
  changeSearchType(searchType) {
    this.searchType = searchType;
    this.args.onChangeQueryParams?.({
      searchType: searchType === DEFAULT_SEARCH_TYPE ? null : searchType,
    });
    this.load();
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
