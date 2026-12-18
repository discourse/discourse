import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";
import { DEFAULT_PERIOD } from "discourse/admin/controllers/admin-search-logs/index";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

// Spike: Logs & screening › Search logs is today's search logs list,
// filtering in the tab instead of through query params.
export default class AdminFeatureSearchLogs extends Component {
  @tracked logs = null;
  @tracked loading = true;
  @tracked period = DEFAULT_PERIOD;
  @tracked searchType = "all";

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
    this.load();
  }

  @action
  changeSearchType(searchType) {
    this.searchType = searchType;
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
