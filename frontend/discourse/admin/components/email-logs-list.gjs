import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import EmailLog from "discourse/admin/models/email-log";
import HorizontalScrollSyncWrapper from "discourse/components/horizontal-scroll-sync-wrapper";
import { addUniqueValuesToArray } from "discourse/lib/array-tools";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import DiscourseURL, {
  applyQueryParams,
  searchParamsFromPath,
} from "discourse/lib/url";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DLoadMore from "discourse/ui-kit/d-load-more";
import { i18n } from "discourse-i18n";

const FILTER_PARAM = "filter";

// Links from before there was one search, by field. They fill it in.
const FIELD_PARAMS = [
  "user",
  "address",
  "type",
  "reply_key",
  "from",
  "to",
  "subject",
  "error",
];

export default class EmailLogsList extends Component {
  @service router;

  @tracked allLoaded = false;
  @tracked loading = false;
  @tracked filter = "";
  @tracked initialFilter = "";
  @tracked initialized = false;
  @tracked loadMoreEnabled = false;
  @autoTrackedArray model;

  sortWithAddressFilter = (addresses) => {
    if (!Array.isArray(addresses) || addresses.length === 0) {
      return [];
    }
    const targetEmail = this.filter;

    if (!targetEmail) {
      return addresses;
    }

    return addresses.sort((a, b) => {
      if (a.includes(targetEmail) && !b.includes(targetEmail)) {
        return -1;
      }
      if (!a.includes(targetEmail) && b.includes(targetEmail)) {
        return 1;
      }
      return 0;
    });
  };

  #sequence = 0;

  get sourceModel() {
    return this.args.sourceModel || EmailLog;
  }

  get filterArgs() {
    const args = { status: this.args.status };
    if (this.filter) {
      args.filter = this.filter;
    }
    return args;
  }

  get ccAddressDisplayThreshold() {
    return this.args.ccAddressDisplayThreshold || 2;
  }

  get canLoadMore() {
    return (
      this.loadMoreEnabled &&
      this.model &&
      this.model.length > 0 &&
      !this.allLoaded &&
      !this.loading
    );
  }

  @action
  initializeComponent() {
    if (!this.initialized) {
      this.initialized = true;

      // router.currentURL, unlike window.location, is also correct under the
      // test environment's mock location
      const params = searchParamsFromPath(this.router.currentURL);

      this.initialFilter = [FILTER_PARAM, ...FIELD_PARAMS]
        .map((name) => params.get(name))
        .find(Boolean);
      this.filter = this.initialFilter?.trim() ?? "";

      this.loadLogs();
    }
  }

  @action
  async loadLogs(loadMore = false) {
    if (loadMore && (this.loading || this.allLoaded)) {
      return;
    }

    const sequence = ++this.#sequence;
    this.loading = true;

    if (!loadMore && this.model) {
      this.allLoaded = false;
    }

    try {
      const logs = await this.sourceModel.findAll(
        this.filterArgs,
        loadMore ? this.model?.length : null
      );

      // A slower, earlier search would replace the latest one's results.
      if (sequence !== this.#sequence) {
        return;
      }

      if (this.model && loadMore) {
        addUniqueValuesToArray(this.model, logs);

        if (logs.length < 50) {
          this.allLoaded = true;
        }
      } else {
        this.model = logs;
        this.allLoaded = logs.length < 50;
        this.loadMoreEnabled = true;
      }
    } finally {
      if (sequence === this.#sequence) {
        this.loading = false;
      }
    }
  }

  @action
  updateFilter(event) {
    this.filter = event.target.value.trim();
    this.loadMoreEnabled = false;
    discourseDebounce(this, this.applyFilters, INPUT_DELAY);
  }

  @action
  resetFilter() {
    this.filter = "";
    this.loadMoreEnabled = false;
    discourseDebounce(this, this.applyFilters, INPUT_DELAY);
  }

  applyFilters() {
    this.syncFiltersToUrl();
    this.loadLogs();
  }

  syncFiltersToUrl() {
    // no currentURL means the router isn't live (e.g. rendering tests)
    if (!this.router.currentURL) {
      return;
    }

    const updates = Object.fromEntries(
      FIELD_PARAMS.map((name) => [name, null])
    );
    updates[FILTER_PARAM] = this.filter || null;

    DiscourseURL.replaceState(
      applyQueryParams(this.router.currentURL, updates)
    );
  }

  @action
  loadMore() {
    this.loadLogs(true);
  }

  @action
  handleShowIncomingEmail(id, event) {
    event?.preventDefault();
    if (this.args.onShowEmail) {
      this.args.onShowEmail(id);
    }
  }

  <template>
    <DFilterControls
      @initialTextFilter={{this.initialFilter}}
      @inputPlaceholder={{i18n @filterPlaceholder}}
      @onResetFilters={{this.resetFilter}}
      @onTextFilterChange={{this.updateFilter}}
      @showNoResults={{false}}
    />

    <DLoadMore
      @action={{this.loadMore}}
      @enabled={{this.canLoadMore}}
      @rootMargin="0px 0px 250px 0px"
      {{didInsert this.initializeComponent}}
    >
      <HorizontalScrollSyncWrapper>
        <table class="table email-list">
          <thead>
            <tr>
              <th>{{i18n "admin.email.sent_at"}}</th>
              {{#each @headers as |header|}}
                <th colspan={{header.colspan}}>{{i18n header.key}}</th>
              {{/each}}
            </tr>
          </thead>
          <tbody>
            {{#each this.model as |emailLog|}}
              {{yield
                emailLog
                this.ccAddressDisplayThreshold
                this.sortWithAddressFilter
                this.handleShowIncomingEmail
              }}
            {{else}}
              {{#unless this.loading}}
                <tr>
                  <td colspan="6">{{i18n "admin.email.logs.none"}}</td>
                </tr>
              {{/unless}}
            {{/each}}
          </tbody>
        </table>
      </HorizontalScrollSyncWrapper>
    </DLoadMore>

    <DConditionalLoadingSpinner @condition={{this.loading}} />
  </template>
}
