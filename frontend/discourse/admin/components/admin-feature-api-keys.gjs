import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ApiKeysList from "discourse/admin/components/admin-config-areas/api-keys-list";
import {
  activeApiKeyOrder,
  apiKeyListParams,
  isApiKeySortAscending,
  nextApiKeySort,
} from "discourse/admin/lib/api-keys-list";
import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const CLEARED_FILTERS = {
  created_by_id: null,
  created_from: null,
  created_through: null,
  username: null,
  uses_default: null,
};

// Spike: Developers › API keys › API keys is the API keys list; its filters
// and sorting live in the tab's query params.
export default class AdminFeatureApiKeys extends Component {
  @service store;

  @tracked apiKeys = null;
  @tracked order = null;
  @tracked asc = null;
  @tracked filters;

  #sequence = 0;

  constructor() {
    super(...arguments);
    const queryParams = this.args.queryParams ?? {};
    this.order = queryParams.order ?? null;
    this.asc = queryParams.asc ?? null;
    this.filters = normalizeApiKeyFilters(queryParams);
    this.load();
  }

  get activeOrder() {
    return activeApiKeyOrder(this.order);
  }

  get newKeyQueryParams() {
    return { username: this.filters.username ?? null };
  }

  get isAscending() {
    return isApiKeySortAscending(this.asc);
  }

  /** Mirrors ApiKeysList, which offers its own add action then. */
  get isEmptyWithoutFilters() {
    const { created_by_id, username, uses_default } = this.filters;
    return (
      !this.apiKeys?.content.length &&
      !created_by_id &&
      !username &&
      !uses_default
    );
  }

  @action
  async load() {
    const sequence = ++this.#sequence;
    try {
      const apiKeys = await this.store.findAll(
        "api-key",
        apiKeyListParams({ order: this.order, asc: this.asc, ...this.filters })
      );
      if (sequence === this.#sequence) {
        this.apiKeys = apiKeys;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async loadMore() {
    try {
      await this.apiKeys.loadMore();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  updateSort(column) {
    const { order, asc } = nextApiKeySort(this, column);
    this.order = order;
    this.asc = asc;
    this.args.onChangeQueryParams?.({ order, asc });
    this.load();
  }

  @action
  showAll() {
    this.filters = {};
    this.args.onChangeQueryParams?.(CLEARED_FILTERS);
    this.load();
  }

  <template>
    <DPageSubheader @hideActions={{this.isEmptyWithoutFilters}}>
      <:actions as |actions|>
        <actions.Primary
          @label="admin.api_keys.add"
          @route="adminApiKeyNew"
          @routeModels={{hash queryParams=this.newKeyQueryParams}}
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{eq this.apiKeys null}}>
      <ApiKeysList
        @apiKeys={{this.apiKeys}}
        @asc={{this.isAscending}}
        @filters={{this.filters}}
        @loadMore={{this.loadMore}}
        @onRevoked={{this.load}}
        @onShowAll={{this.showAll}}
        @onSort={{this.updateSort}}
        @order={{this.activeOrder}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
