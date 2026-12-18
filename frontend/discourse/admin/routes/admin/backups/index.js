import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminBackupsIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "backups", "backups"];
}
