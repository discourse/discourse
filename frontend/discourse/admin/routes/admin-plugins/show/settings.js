import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";
import { i18n } from "discourse-i18n";

// A plugin whose settings page has no tab of its own (Automation, AI) lists
// the page in the redirect map; the others show their feature's tab here.
export default class AdminPluginsShowSettingsRoute extends FeatureTabRedirectRoute {
  queryParams = {
    filter: { replace: true },
  };

  async model(params) {
    const plugin = this.modelFor("adminPlugins.show");
    return {
      plugin,
      initialFilter: params.filter,
    };
  }

  titleToken() {
    return i18n("admin.plugins.change_settings_short");
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.set("filter", "");
    }
  }
}
