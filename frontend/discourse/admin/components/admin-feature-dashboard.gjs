import Component from "@glimmer/component";
import { action } from "@ember/object";
import AdminDashboardPage from "discourse/admin/components/admin-dashboard-page";
import { DEFAULT_PERIOD } from "discourse/admin/lib/dashboard-date-range";

// Spike: Analytics › Dashboard is today's dashboard, its date range in the
// tab's URL (`range`, `start_date`, `end_date`; the default range stays out).
export default class AdminFeatureDashboard extends Component {
  @action
  changeQueryParams(params) {
    this.args.onChangeQueryParams({
      ...params,
      range: params.range === DEFAULT_PERIOD ? null : params.range,
    });
  }

  <template>
    <AdminDashboardPage
      @embedded={{true}}
      @endDate={{@queryParams.end_date}}
      @onChangeQueryParams={{this.changeQueryParams}}
      @range={{@queryParams.range}}
      @startDate={{@queryParams.start_date}}
    />
  </template>
}
