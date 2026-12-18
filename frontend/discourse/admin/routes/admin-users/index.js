import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminUsersIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["people", "users", "all-users"];
}
