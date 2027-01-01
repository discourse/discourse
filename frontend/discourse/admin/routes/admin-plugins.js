import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import AdminPlugin from "discourse/admin/models/admin-plugin";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminPluginsRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  async model() {
    const plugins = await this.store.findAll("plugin");
    return plugins.content.map((plugin) => AdminPlugin.create(plugin));
  }

  // Not for a plugin's page in a feature, whose title names the feature.
  titleToken() {
    const { currentUser, router, siteSettings } = this;
    return currentFeatureTrail({ currentUser, router, siteSettings })
      ? null
      : i18n("admin.plugins.title");
  }
}
