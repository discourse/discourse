import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import StoreService from "discourse/services/store";

export default class AdminGroupsIndexController extends Controller {
  @service(() => StoreService) store;

  queryParams = ["order", "asc", "filter", "type"];

  /** @type {string | null} */
  order = null;

  /** @type {boolean | string | null} */
  asc = null;
  filter = "";

  /** @type {string | null} */
  type = null;

  /** @type {import("discourse/models/result-set").default | null} */
  groups = null;

  @action
  onTypeChanged(type) {
    this.set("type", type);
  }

  @action
  onFilterChanged(filter) {
    discourseDebounce(this, this._debouncedFilter, filter, INPUT_DELAY);
  }

  async _debouncedFilter(filter) {
    this.set("filter", filter);
    await this._fetchGroups();
  }

  async _fetchGroups() {
    const params = {
      order: this.order,
      asc: this.asc,
      filter: this.filter,
      type: this.type,
    };
    const groups = await this.store.findAll("group", params);
    this.set("model.groups", groups);
  }
}
