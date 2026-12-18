import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminConfigFlagsSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["moderation", "moderation", "settings"];
}
