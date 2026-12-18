import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// A login provider's settings page opens its tab in Login providers. A
// third-party plugin's page without a tab still renders here (not in the
// Sign-up & login tab that covers the parent route).
export default class AdminConfigLoginPluginTabRoute extends FeatureTabRedirectRoute {
  beforeModel(transition) {
    const found = featureTabForRoute(transition.to);
    if (found?.tab.route !== "adminConfig.login.plugin-tab") {
      return;
    }
    this.featureTab = [found.section.id, found.item.id, found.tab.id];
    super.beforeModel(transition);
  }
}
