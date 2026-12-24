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

const parseDate = (value) => (value ? moment(value) : null);

// Spike: Logs & screening › Staff actions is today's staff action logs,
// filtering in the tab; the filters live in the tab's `filters` query param
// (JSON) and the date range in `startDate` and `endDate`, as on today's page.
export default class AdminFeatureStaffActionLogs extends Component {
  state = this.#createState();

  willDestroy() {
    super.willDestroy(...arguments);
    this.state.cancelSearch();
  }

  #createState() {
    const state = StaffActionLogsState.create();
    setOwner(state, getOwner(this));
    state.resetFilters();
    const {
      filters: savedFilters,
      startDate,
      endDate,
    } = this.args.queryParams ?? {};
    state.setProperties({
      startDate: parseDate(startDate),
      endDate: parseDate(endDate),
    });
    const filters = parseFilters(savedFilters);
    if (filters) {
      state.setProperties({
        filters: EmberObject.create(filters),
        initialSearch: filters.search,
        search: filters.search,
      });
    }
    state.onFiltersChange = (changed) => {
      const empty = Object.keys(changed).length === 0;
      this.args.onChangeQueryParams?.({
        filters: empty ? null : JSON.stringify(changed),
      });
      state.notifyPropertyChange("filters");
    };
    state.onDateRangeChange = ({ from, to }) =>
      this.args.onChangeQueryParams?.({
        startDate: from?.toISOString() ?? null,
        endDate: to?.toISOString() ?? null,
      });
    return state;
  }

  <template><AdminStaffActionLogs @state={{this.state}} /></template>
}
