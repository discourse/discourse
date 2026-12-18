import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminApiKeysSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["developers", "api-keys", "settings"];
}
