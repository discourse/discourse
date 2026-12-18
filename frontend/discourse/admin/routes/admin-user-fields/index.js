import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminUserFieldsIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["members", "user-fields", "user-fields"];
}
