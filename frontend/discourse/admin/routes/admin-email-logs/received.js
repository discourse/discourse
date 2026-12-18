import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailLogsReceivedRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "email-logs", "received"];
}
