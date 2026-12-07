import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";

export default class AdminApiKeysIndexController extends Controller {
  @tracked username = null;

  queryParams = ["username"];

  get filteredUsername() {
    return this.username?.trim() || null;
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
