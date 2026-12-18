import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";
import { popupAjaxError } from "discourse/lib/ajax-error";

export default class AdminApiKeysIndexController extends Controller {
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
    return this.order === "created_at" || this.order === "last_used_at"
      ? this.order
      : "created_at";
  }

  get filters() {
    return normalizeApiKeyFilters(this);
  }

  get isAscending() {
    return this.asc === true || this.asc === "true";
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
  updateSort(column) {
    if (this.activeOrder === column) {
      const nextAsc = !this.isAscending;
      this.order = column === "created_at" && !nextAsc ? null : column;
      this.asc = nextAsc ? "true" : null;
    } else {
      this.order = column === "created_at" ? null : column;
      this.asc = null;
    }
  }
}
