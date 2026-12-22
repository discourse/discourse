import Component from "@glimmer/component";
import EmberObject from "@ember/object";
import { getOwner, setOwner } from "@ember/owner";
import AdminStaffActionLogs from "discourse/admin/components/admin-staff-action-logs";
import StaffActionLogsState from "discourse/admin/lib/staff-action-logs-state";

function parseFilters(value) {
  try {
    return value ? JSON.parse(value) : null;
  } catch {
    return null;
  }
}

function parseDate(value) {
  const date = value ? moment(value) : null;
  return date?.isValid() ? date : null;
}

/**
 * Logs & screening › Staff actions in its feature tab: today's staff action
 * logs, filtering in place, with the filters in the tab's `filters` (JSON),
 * `startDate` and `endDate` query params, as on today's page.
 */
export default class AdminFeatureStaffActionLogs extends Component {
  state = this.#createState();

  #createState() {
    const state = StaffActionLogsState.create();
    setOwner(state, getOwner(this));
    state.resetFilters();
    const filters = parseFilters(this.args.queryParams?.filters);
    if (filters) {
      state.set("filters", EmberObject.create(filters));
    }
    state.setProperties({
      startDate: parseDate(this.args.queryParams?.startDate),
      endDate: parseDate(this.args.queryParams?.endDate),
    });
    state.onFiltersChange = (changed) => {
      const empty = Object.keys(changed).length === 0;
      this.args.onChangeQueryParams?.({
        filters: empty ? null : JSON.stringify(changed),
      });
    };
    state.onDateRangeChange = ({ from, to }) =>
      this.args.onChangeQueryParams?.({
        startDate: from?.toISOString(),
        endDate: to?.toISOString(),
      });
    return state;
  }

  <template><AdminStaffActionLogs @state={{this.state}} /></template>
}
