import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminBackupsSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "backups", "settings"];
}
