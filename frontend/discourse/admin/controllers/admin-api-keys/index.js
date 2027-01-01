import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import {
  activeApiKeyOrder,
  isApiKeySortAscending,
  nextApiKeySort,
} from "discourse/admin/lib/api-keys-list";
import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";
import { popupAjaxError } from "discourse/lib/ajax-error";

export default class AdminApiKeysIndexController extends Controller {
  @service router;

  @tracked asc = null;
  @tracked order = null;

  @tracked created_by_id = null;
  @tracked created_from = null;
  @tracked created_through = null;
  @tracked username = null;
  @tracked uses_default = null;

  queryParams = [
    "username",
    "created_by_id",
    "created_from",
    "created_through",
    "uses_default",
    "order",
    "asc",
  ];

  get activeOrder() {
    return activeApiKeyOrder(this.order);
  }

  get filters() {
    return normalizeApiKeyFilters(this);
  }

  get isAscending() {
    return isApiKeySortAscending(this.asc);
  }

  @action
  async loadMore() {
    try {
      await this.model.loadMore();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  refreshList() {
    return this.router.refresh("adminApiKeys.index");
  }

  @action
  updateSort(column) {
    const { order, asc } = nextApiKeySort(this, column);
    this.order = order;
    this.asc = asc;
  }
}
