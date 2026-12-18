import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailLogsSkippedRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "email-logs", "skipped"];
}
