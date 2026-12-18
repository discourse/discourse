import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminApiKeysIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["developers", "api-keys", "api-keys"];
}
