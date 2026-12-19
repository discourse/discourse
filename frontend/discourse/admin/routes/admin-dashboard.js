import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// /admin/dashboard (admins' dashboard; /admin is their Home) opens
// Analytics › Dashboard, date range included.
export default class AdminDashboardPageRoute extends FeatureTabRedirectRoute {
  queryParams = {
    range: { replace: true },
    start_date: { replace: true },
    end_date: { replace: true },
  };
}
