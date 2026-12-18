import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailAdvancedTestRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "email-settings", "advanced-test"];
}
