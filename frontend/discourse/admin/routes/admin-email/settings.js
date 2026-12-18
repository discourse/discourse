import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["your-site", "email-settings", "settings"];
}
