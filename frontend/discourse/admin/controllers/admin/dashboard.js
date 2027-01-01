import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { DEFAULT_PERIOD } from "discourse/admin/lib/dashboard-date-range";

export default class AdminDashboardController extends Controller {
  @tracked range = DEFAULT_PERIOD;

  /** @type {string | null} */
  @tracked start_date = null;

  /** @type {string | null} */
  @tracked end_date = null;

  queryParams = ["range", "start_date", "end_date"];

  @action
  changeQueryParams(params) {
    this.setProperties(params);
  }
}
