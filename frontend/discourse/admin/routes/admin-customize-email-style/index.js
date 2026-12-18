import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminCustomizeEmailStyleIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "email-settings", "appearance"];
}
