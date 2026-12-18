import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailLogsBouncedRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "email-logs", "bounced"];
}
