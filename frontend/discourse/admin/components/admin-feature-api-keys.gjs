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
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Developers › API keys › API keys is today's API keys list, sorting
// in the tab instead of through query params.
export default class AdminFeatureApiKeys extends Component {
  @service store;

  @tracked apiKeys = null;
  @tracked order = null;
  @tracked asc = null;

  #sequence = 0;

  constructor() {
    super(...arguments);
    this.load();
  }

  get activeOrder() {
    return activeApiKeyOrder(this.order);
  }

  get isAscending() {
    return isApiKeySortAscending(this.asc);
  }

  async load() {
    const sequence = ++this.#sequence;
    try {
      const apiKeys = await this.store.findAll(
        "api-key",
        apiKeyListParams({ order: this.order, asc: this.asc })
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
    this.load();
  }

  <template>
    <DPageSubheader @titleLabel={{i18n "admin.config.api_keys.title"}}>
      <:actions as |actions|>
        <actions.Primary
          @label="admin.api_keys.add"
          @route="adminApiKeys.new"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{if this.apiKeys false true}}>
      <ApiKeysList
        @apiKeys={{this.apiKeys}}
        @asc={{this.isAscending}}
        @filters={{hash}}
        @loadMore={{this.loadMore}}
        @onSort={{this.updateSort}}
        @order={{this.activeOrder}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
