import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailServerSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "email-settings", "server"];
}
