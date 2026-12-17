import Controller from "@ember/controller";
import { dependentKeyCompat } from "@ember/object/compat";
import { getOwner, setOwner } from "@ember/owner";
import StaffActionLogsState from "discourse/admin/lib/staff-action-logs-state";

export default class AdminLogsStaffActionLogsController extends Controller {
  queryParams = ["filters", "startDate", "endDate"];

  state = this.#createState();

  /** @returns {StaffActionLogsState["filters"]} */
  @dependentKeyCompat
  get filters() {
    return this.state.filters;
  }

  /** @param {StaffActionLogsState["filters"]} value */
  set filters(value) {
    this.state.set("filters", value);
  }

  @dependentKeyCompat
  get startDate() {
    return this.state.startDate;
  }

  set startDate(value) {
    this.state.set("startDate", value);
  }

  @dependentKeyCompat
  get endDate() {
    return this.state.endDate;
  }

  set endDate(value) {
    this.state.set("endDate", value);
  }

  resetFilters() {
    this.state.resetFilters();
  }

  #createState() {
    const state = StaffActionLogsState.create({
      onFiltersChange: (filters) => this.send("onFiltersChange", filters),
    });
    setOwner(state, getOwner(this));
    return state;
  }
}
