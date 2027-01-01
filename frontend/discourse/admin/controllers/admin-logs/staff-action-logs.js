import Controller from "@ember/controller";
import { withStaffActionLogs } from "discourse/admin/lib/staff-action-logs-state";

export default class AdminLogsStaffActionLogsController extends withStaffActionLogs(
  Controller
) {
  queryParams = ["filters", "startDate", "endDate"];

  // The route mirrors the filters in the URL.
  filtersChanged(filters) {
    this.send("onFiltersChange", filters);
  }
}
