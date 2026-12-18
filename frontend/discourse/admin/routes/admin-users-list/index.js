import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminUsersListIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["members", "users", "all-users"];
}
