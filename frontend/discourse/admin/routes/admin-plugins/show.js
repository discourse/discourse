import { service } from "@ember/service";
import { titleInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import AdminPlugin from "discourse/admin/models/admin-plugin";
import { ajax } from "discourse/lib/ajax";
import { sanitize } from "discourse/lib/text";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsShowRoute extends DiscourseRoute {
  @service adminPluginNavManager;
  @service currentUser;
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

  // A plugin page a feature tab opens is named like core tabs: by its tab and
  // its feature.
  titleToken() {
    const { currentUser, router, siteSettings } = this;
    const trail = currentFeatureTrail({ currentUser, router, siteSettings });
    return trail
      ? titleInFeature(trail)
      : this.adminPluginNavManager.currentPlugin.nameTitleized;
  }
}
