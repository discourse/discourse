import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";
import { DEFAULT_PERIOD } from "discourse/admin/lib/search-logs";
import { ajax } from "discourse/lib/ajax";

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

  @action
  async load() {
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
  changePeriod(reload, period) {
    this.period = period;
    this.args.onChangeQueryParams?.({
      period: period === DEFAULT_PERIOD ? null : period,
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
        @loading={{this.loading}}
        @logs={{this.logs}}
        @onChangePeriod={{fn this.changePeriod reload}}
        @onChangeSearchType={{fn this.changeSearchType reload}}
        @period={{this.period}}
        @searchType={{this.searchType}}
      />
    </AdminLoadedContent>
  </template>
}
