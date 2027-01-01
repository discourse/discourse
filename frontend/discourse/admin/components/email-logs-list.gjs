import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat, get } from "@ember/helper";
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
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

// In the new navigation, one search covers every field. Links with a field of
// their own fill it in.
const SEARCH = { property: "search", name: "filter" };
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
  @service siteSettings;

  @tracked allLoaded = false;
  @tracked loading = false;
  @tracked filterValues = {};
  @tracked initialSearch = "";
  @tracked initialized = false;
  @tracked loadMoreEnabled = false;
  @autoTrackedArray model;

  sortWithAddressFilter = (addresses) => {
    if (!Array.isArray(addresses) || addresses.length === 0) {
      return [];
    }
    const targetEmail = this.hasSearch
      ? this.filterValues.search
      : this.filterValues.filterAddress;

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

  get hasSearch() {
    return this.siteSettings.admin_new_navigation;
  }

  get filters() {
    return this.hasSearch ? [SEARCH] : (this.args.filters ?? []);
  }

  get sourceModel() {
    return this.args.sourceModel || EmailLog;
  }

  get filterArgs() {
    const args = { status: this.args.status };

    this.filters.forEach(({ property, name }) => {
      const value = this.filterValues[property];
      if (value) {
        args[name] = value;
      }
    });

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

      if (this.hasSearch) {
        this.initialSearch = this.#searchFromUrl();
        this.filterValues = { [SEARCH.property]: this.initialSearch };
      } else {
        // router.currentURL, unlike window.location, is also correct under the
        // test environment's mock location
        const params = searchParamsFromPath(this.router.currentURL);

        const initialValues = {};
        this.filters.forEach((filter) => {
          initialValues[filter.property] = params.get(filter.name) || "";
        });
        this.filterValues = initialValues;
      }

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
  updateFilter(filterName, event) {
    const filterConfig = this.filters.find((f) => f.name === filterName);
    if (filterConfig) {
      this.filterValues = {
        ...this.filterValues,
        [filterConfig.property]: event.target.value,
      };
      this.loadMoreEnabled = false;
      discourseDebounce(this, this.applyFilters, INPUT_DELAY);
    }
  }

  @action
  updateSearch(event) {
    this.updateFilter(SEARCH.name, {
      target: { value: event.target.value.trim() },
    });
  }

  @action
  resetSearch() {
    this.updateFilter(SEARCH.name, { target: { value: "" } });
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

    const updates = this.hasSearch
      ? Object.fromEntries(FIELD_PARAMS.map((name) => [name, null]))
      : {};
    this.filters.forEach(({ property, name }) => {
      updates[name] = this.filterValues[property];
    });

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

  #searchFromUrl() {
    const params = searchParamsFromPath(this.router.currentURL);
    return (
      [SEARCH.name, ...FIELD_PARAMS]
        .map((name) => params.get(name)?.trim())
        .find(Boolean) ?? ""
    );
  }

  <template>
    {{#if this.hasSearch}}
      <DFilterControls
        @initialTextFilter={{this.initialSearch}}
        @inputPlaceholder={{i18n (concat "admin.email.logs.search." @logType)}}
        @onResetFilters={{this.resetSearch}}
        @onTextFilterChange={{this.updateSearch}}
        @showNoResults={{false}}
      />
    {{/if}}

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
            {{#unless this.hasSearch}}
              <tr class="filters">
                <td><span class="sr-only">
                    {{i18n "admin.email.logs.filters.title"}}</span>
                </td>
                {{#each @filters as |filter|}}
                  <td>
                    <DTextField
                      @placeholderKey={{filter.placeholder}}
                      @value={{get this.filterValues filter.property}}
                      {{on "input" (fn this.updateFilter filter.name)}}
                    />
                  </td>
                {{/each}}
                {{#each @extraFilterCells as |cell|}}
                  <td>{{#if cell.content}}{{cell.content}}{{/if}}</td>
                {{/each}}
              </tr>
            {{/unless}}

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
