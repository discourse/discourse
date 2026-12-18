import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminConfigFlagsIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["moderation", "moderation", "flags"];
}
