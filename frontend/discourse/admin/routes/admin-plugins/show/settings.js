import { action } from "@ember/object";
import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminPluginsShowSettingsRoute extends DiscourseRoute {
  @service siteSettings;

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

  // A phone's header names the plugin, unless the settings are a feature's tab
  // (the admin route names the feature then).
  @action
  _collectTitleTokens(tokens) {
    if (this.siteSettings.admin_new_navigation) {
      tokens.pageTitle = this.modelFor("adminPlugins.show")?.nameTitleized;
    }
    return super._collectTitleTokens(tokens);
  }
}
