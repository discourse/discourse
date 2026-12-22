import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminConfigAreasPlugins from "discourse/admin/components/admin-config-areas/plugins";
import AdminPlugin from "discourse/admin/models/admin-plugin";
import { adminRouteValid } from "discourse/lib/admin-utilities";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

/**
 * Today's installed plugins list (/admin/plugins) in the Plugins feature tab.
 */
export default class AdminFeaturePlugins extends Component {
  @service router;
  @service store;

  @tracked plugins = null;

  constructor() {
    super(...arguments);
    this.#load();
  }

  get loading() {
    return this.plugins === null;
  }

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

  async #load() {
    try {
      const plugins = await this.store.findAll("plugin");
      this.plugins = plugins.content.map((plugin) =>
        AdminPlugin.create(plugin)
      );
    } catch (error) {
      popupAjaxError(error);
    }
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
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <AdminConfigAreasPlugins @plugins={{this.plugins}} />
    </DConditionalLoadingSpinner>
  </template>
}
