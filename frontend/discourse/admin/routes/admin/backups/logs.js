import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminBackupsLogsRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "backups", "logs"];
}
