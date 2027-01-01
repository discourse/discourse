import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ApiKeysList from "discourse/admin/components/admin-config-areas/api-keys-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import {
  activeApiKeyOrder,
  apiKeyListParams,
  isApiKeySortAscending,
  nextApiKeySort,
} from "discourse/admin/lib/api-keys-list";
import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

const CLEARED_FILTERS = {
  created_by_id: null,
  created_from: null,
  created_through: null,
  username: null,
  uses_default: null,
};

/**
 * Today's API keys list (/admin/api/keys) in the API keys feature tab. Its
 * filters and sorting are the tab's query params.
 */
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
  }

  get activeOrder() {
    return activeApiKeyOrder(this.order);
  }

  get isAscending() {
    return isApiKeySortAscending(this.asc);
  }

  get newKeyQueryParams() {
    return { username: this.filters.username ?? null };
  }

  // ApiKeysList has its own add button then.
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
    const apiKeys = await this.store.findAll(
      "api-key",
      apiKeyListParams({ order: this.order, asc: this.asc, ...this.filters })
    );
    if (sequence === this.#sequence) {
      this.apiKeys = apiKeys;
    }
  }

  @action
  async refresh() {
    try {
      await this.load();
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
    this.refresh();
  }

  @action
  showAll() {
    this.filters = normalizeApiKeyFilters({});
    this.args.onChangeQueryParams?.(CLEARED_FILTERS);
    this.refresh();
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.api_keys.header_description"}}
      @hideHeaderActions={{this.isEmptyWithoutFilters}}
      @titleLabel={{i18n "admin.config.api_keys.title"}}
    >
      <:actions as |actions|>
        <actions.Primary
          class="admin-api-keys__add"
          @label="admin.api_keys.add"
          @route="adminApiKeyNew"
          @routeModels={{hash queryParams=this.newKeyQueryParams}}
        />
      </:actions>
    </DPageSubheader>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.apiKeys}}>
      <ApiKeysList
        @apiKeys={{this.apiKeys}}
        @asc={{this.isAscending}}
        @filters={{this.filters}}
        @loadMore={{this.loadMore}}
        @newKeyRoute="adminApiKeyNew"
        @onRevoked={{this.refresh}}
        @onShowAll={{this.showAll}}
        @onSort={{this.updateSort}}
        @order={{this.activeOrder}}
      />
    </AdminLoadedContent>
  </template>
}
