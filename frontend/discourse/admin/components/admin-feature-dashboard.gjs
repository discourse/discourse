import Component from "@glimmer/component";
import { action } from "@ember/object";
import AdminDashboardPage from "discourse/admin/components/admin-dashboard-page";
import { DEFAULT_PERIOD } from "discourse/admin/lib/dashboard-date-range";

// Analytics › Dashboard: today's dashboard, with its date range (`range`,
// `start_date`, `end_date`) in the tab's URL. The default range stays out of
// it, as on today's page.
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
