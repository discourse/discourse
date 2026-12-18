import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminUsersListIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["people", "users", "all-users"];
}
