import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminSearchLogsIndexRoute extends FeatureTabRedirectRoute {
  queryParams = {
    period: { replace: true },
    searchType: { replace: true },
  };
}
