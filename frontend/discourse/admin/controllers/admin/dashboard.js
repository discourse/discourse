import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";

const QUERY_PARAMS = ["range", "start_date", "end_date"];

// Home: the date range of the dashboard on it is in the URL.
export default class AdminHomeController extends Controller {
  @tracked range = null;
  @tracked start_date = null;
  @tracked end_date = null;

  queryParams = QUERY_PARAMS;

  get dashboardQueryParams() {
    return Object.fromEntries(QUERY_PARAMS.map((name) => [name, this[name]]));
  }

  @action
  changeDashboardQueryParams(params) {
    for (const name of QUERY_PARAMS) {
      this[name] = params[name] ?? null;
    }
  }
}
