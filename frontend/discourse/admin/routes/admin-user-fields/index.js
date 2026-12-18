import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminUserFieldsIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["people", "users", "user-fields"];
}
