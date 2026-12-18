import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { DEFAULT_PERIOD } from "discourse/admin/lib/dashboard-date-range";

// The dashboard's date range, in the URL. AdminDashboardPage owns the rest.
export default class AdminDashboardController extends Controller {
  @tracked range = DEFAULT_PERIOD;

  /** @type {string | null} */
  @tracked start_date = null;

  /** @type {string | null} */
  @tracked end_date = null;

  queryParams = ["range", "start_date", "end_date"];

  @action
  changeQueryParams({ range, start_date, end_date }) {
    this.range = range;
    this.start_date = start_date;
    this.end_date = end_date;
  }
}
