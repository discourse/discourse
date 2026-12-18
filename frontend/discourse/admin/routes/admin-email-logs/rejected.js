import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailLogsRejectedRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "email-logs", "rejected"];
}
