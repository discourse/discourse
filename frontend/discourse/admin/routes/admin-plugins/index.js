import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminPluginsIndexRoute extends FeatureTabRedirectRoute {
  queryParams = { filter: { replace: true } };
}
