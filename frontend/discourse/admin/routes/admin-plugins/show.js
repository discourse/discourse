import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import AdminPlugin from "discourse/admin/models/admin-plugin";
import { ajax } from "discourse/lib/ajax";
import { sanitize } from "discourse/lib/text";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsShowRoute extends DiscourseRoute {
  @service adminPluginNavManager;
  @service router;
  @service siteSettings;

  async model(params) {
    const pluginId = sanitize(params.plugin_id).substring(0, 100);
    const pluginAttrs = await ajax(`/admin/plugins/${pluginId}.json`);
    return AdminPlugin.create(pluginAttrs);
  }

  afterModel(model) {
    this.adminPluginNavManager.currentPlugin = model;
  }

  deactivate() {
    this.adminPluginNavManager.currentPlugin = null;
  }

  // A plugin page a feature tab opens is named like core tabs: by its tab,
  // or by its feature when that is the only tab.
  titleToken() {
    const trail = currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
      siteSettings: this.siteSettings,
    });
    if (trail) {
      return trail.item.tabs.length > 1 ? trail.tab.name : trail.item.name;
    }
    return this.adminPluginNavManager.currentPlugin.nameTitleized;
  }
}
