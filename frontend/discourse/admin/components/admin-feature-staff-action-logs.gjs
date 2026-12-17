import Component from "@glimmer/component";
import { getOwner, setOwner } from "@ember/owner";
import AdminStaffActionLogs from "discourse/admin/components/admin-staff-action-logs";
import StaffActionLogsState from "discourse/admin/lib/staff-action-logs-state";

// Spike: Logs & screening › Staff actions is today's staff action logs,
// filtering in the tab instead of through query params.
export default class AdminFeatureStaffActionLogs extends Component {
  state = this.#createState();

  #createState() {
    const state = StaffActionLogsState.create();
    setOwner(state, getOwner(this));
    state.resetFilters();
    return state;
  }

  <template><AdminStaffActionLogs @state={{this.state}} /></template>
}
