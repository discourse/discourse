import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import { configNavForPlugin } from "discourse/lib/admin-plugin-config-nav";

export default class AdminPluginNavManager extends Service {
  @tracked currentPlugin;

  get currentConfigNav() {
    return this.configNavFor(this.currentPlugin);
  }

  get currentPluginDefaultRoute() {
    return this.defaultRouteFor(this.currentPlugin);
  }

  configNavFor(plugin) {
    const configNav = configNavForPlugin(plugin.id);
    const settingsNav = {
      links: [
        {
          label: "admin.plugins.change_settings_short",
          route: "adminPlugins.show.settings",
        },
      ],
    };

    // Not all plugins have a more complex config UI and navigation,
    // in that case only the settings route will be available.
    if (!configNav) {
      return settingsNav;
    }

    // Automatically inject the settings link.
    if (
      !configNav.links
        .map((item) => item.route)
        .includes("adminPlugins.show.settings")
    ) {
      configNav.links.push(settingsNav.links[0]);
    }
    return configNav;
  }

  defaultRouteFor(plugin) {
    const configNavLinks = this.configNavFor(plugin).links;
    const linksExceptSettings = configNavLinks.filter(
      (link) => link.route !== "adminPlugins.show.settings"
    );

    // Some plugins only have the Settings route, if so it's fine to use it as default.
    if (linksExceptSettings.length === 0) {
      return configNavLinks[0].route;
    }

    return linksExceptSettings[0].route;
  }
}
