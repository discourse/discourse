import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailServerSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["your-site", "email-settings", "server"];
}
