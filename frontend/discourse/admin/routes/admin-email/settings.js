import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "email-settings", "settings"];
}
