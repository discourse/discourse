import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminGroupsSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["members", "groups", "settings"];
}
