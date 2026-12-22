import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreasPlugins from "discourse/admin/components/admin-config-areas/plugins";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminPlugin from "discourse/admin/models/admin-plugin";
import { adminRouteValid } from "discourse/lib/admin-utilities";
import { i18n } from "discourse-i18n";

/**
 * Today's installed plugins list (/admin/plugins) in the Plugins feature tab.
 */
export default class AdminFeaturePlugins extends Component {
  @service router;
  @service store;

  @tracked plugins = null;

  get brokenAdminRoutes() {
    return (this.plugins ?? [])
      .filter(
        (plugin) =>
          plugin.enabled &&
          plugin.adminRoute &&
          !plugin.adminRoute.auto_generated
      )
      .map((plugin) => plugin.adminRoute)
      .filter((route) => !adminRouteValid(this.router, route));
  }

  @action
  async load() {
    const plugins = await this.store.findAll("plugin");
    this.plugins = plugins.content.map((plugin) => AdminPlugin.create(plugin));
  }

  <template>
    {{#each this.brokenAdminRoutes as |route|}}
      <div class="alert alert-error">
        {{i18n "admin.plugins.broken_route" name=(i18n route.label)}}
      </div>
    {{/each}}
    <p class="admin-feature-plugins__howto">
      <a href="https://meta.discourse.org/t/install-a-plugin/19157">
        {{i18n "admin.plugins.howto"}}
      </a>
    </p>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.plugins}}>
      <AdminConfigAreasPlugins @plugins={{this.plugins}} />
    </AdminLoadedContent>
  </template>
}
