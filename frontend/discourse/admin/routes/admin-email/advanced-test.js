import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailAdvancedTestRoute extends FeatureTabRedirectRoute {
  featureTab = ["your-site", "email-settings", "advanced-test"];
}
