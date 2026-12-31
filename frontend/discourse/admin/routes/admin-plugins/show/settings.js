import { action } from "@ember/object";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { allSettingsFor } from "discourse/admin/lib/admin-redirects";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";
import { i18n } from "discourse-i18n";

// A plugin whose settings page has no tab of its own (Automation, AI) lists
// the page in the redirect map; the others show their feature's tab here.
export default class AdminPluginsShowSettingsRoute extends FeatureTabRedirectRoute {
  @service currentUser;

  queryParams = {
    filter: { replace: true },
  };

  get #pluginName() {
    return this.modelFor("adminPlugins.show")?.nameTitleized;
  }

  // In a feature the settings have no filter, so a link to one of them opens
  // All settings.
  beforeModel(transition) {
    const { filter } = transition.to.queryParams;
    const sections = visibleAdminIaSections(this.currentUser);
    if (filter && featureTabForRoute(transition.to, sections)) {
      this.router.replaceWith(allSettingsFor(filter));
      return;
    }
    return super.beforeModel(...arguments);
  }

  async model(params) {
    const plugin = this.modelFor("adminPlugins.show");
    return {
      plugin,
      initialFilter: params.filter,
    };
  }

  // The tab holding the settings of a plugin without a feature (Footnotes)
  // doesn't name the plugin.
  titleToken() {
    const trail = currentFeatureTrail(this);
    return trail && !trail.ownPage
      ? this.#pluginName
      : i18n("admin.plugins.change_settings_short");
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.set("filter", "");
    }
  }

  // A phone's header names the feature whose tabs are above the settings, or
  // the plugin where there are none.
  @action
  _collectTitleTokens(tokens) {
    tokens.pageTitle = currentFeatureTrail(this)?.item.name ?? this.#pluginName;
    return super._collectTitleTokens(tokens);
  }
}
