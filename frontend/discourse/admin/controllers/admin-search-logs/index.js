import Controller from "@ember/controller";
import { DEFAULT_PERIOD } from "discourse/admin/lib/search-logs";

export default class AdminSearchLogsIndexController extends Controller {
  loading = false;
  period = DEFAULT_PERIOD;
  searchType = "all";
}
