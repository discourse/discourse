import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";
import { popupAjaxError } from "discourse/lib/ajax-error";

export default class AdminApiKeysIndexController extends Controller {
  @tracked username = null;

  @tracked created_by_id = null;
  @tracked created_from = null;
  @tracked created_through = null;

  queryParams = [
    "username",
    "created_by_id",
    "created_from",
    "created_through",
  ];

  get filters() {
    return normalizeApiKeyFilters(this);
  }

  @action
  async loadMore() {
    try {
      await this.model.loadMore();
    } catch (error) {
      popupAjaxError(error);
    }
  }
}
