import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailLogsSentRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "email-logs", "sent"];
}
