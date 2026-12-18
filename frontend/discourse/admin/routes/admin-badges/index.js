import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminBadgesIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["members", "badges", "badges"];
}
