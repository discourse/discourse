import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import {
  featurePath,
  featureTabForRoute,
} from "discourse/admin/lib/admin-ia-feature-route";
import {
  allToggleSettings,
  changesPluginPages,
  pluginTurned,
} from "discourse/admin/lib/admin-ia-plugin-features";
import SiteSetting from "discourse/admin/models/site-setting";
import { reload } from "discourse/helpers/page-reloader";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import { humanizeList } from "discourse/lib/text";
import DiscourseURL from "discourse/lib/url";
import { i18n } from "discourse-i18n";

// Current values of the settings that switch features on and off, loaded
// once, changed through the normal site setting update. A switch that's off
// and can't be turned on yet (its setting's validation refuses, e.g. a login
// provider without credentials) needs setup.
export default class AdminFeatureToggles extends Service {
  @service appEvents;
  @service dialog;
  @service router;
  @service session;
  @service siteSettingChangeTracker;
  @service toasts;

  @tracked values = {};
  @tracked needsSetupReasons = {};

  // The settings each switch's setting leaves out of effect when it's off.
  dependents = {};

  #loading;
  #failed = false;
  // Saved while a page load has to wait for the next page.
  #switched;

  // The page's own content may fail for the same reason and say so in place,
  // so a failure here doesn't cover it with a dialog.
  load() {
    this.#failed = false;
    this.#loading ??= ajax("/admin/config/site_settings.json", {
      data: { filter_names: allToggleSettings() },
    })
      .then((result) => {
        const bools = result.site_settings.filter((s) => s.type === "bool");
        this.values = Object.fromEntries(
          bools.map((s) => [s.setting, String(s.value) === "true"])
        );
        this.dependents = Object.fromEntries(
          bools.map((s) => [
            s.setting,
            (s.dependents ?? []).filter(
              (d) =>
                !d.depends_on_values || d.depends_on_values.includes("true")
            ),
          ])
        );
        return this.#loadNeedsSetup();
      })
      .catch((error) => {
        this.#loading = null;
        this.#failed = true;
        this.toasts.error({ data: { message: extractError(error) } });
      });
    return this.#loading;
  }

  // For a page that tries again: its switch may have failed with it.
  retry() {
    if (this.#failed) {
      return this.load();
    }
  }

  // Something a switch needs was added or taken away (a login provider's
  // credentials, the default LLM), so it asks again.
  recheckSetup() {
    if (Object.keys(this.values).length) {
      return this.#loadNeedsSetup();
    }
  }

  // Settings that were saved elsewhere, by name: in a form, or by a page's own
  // switch. One can be a switch, or what a switch was missing.
  saved(settings) {
    if (this.#switched || changesPluginPages(settings)) {
      this.session.requiresRefresh = true;
      this.#loadNextPage(settings);
    }
    const switched = Object.entries(settings).filter(([name]) =>
      this.has(name)
    );
    if (switched.length) {
      this.values = {
        ...this.values,
        ...Object.fromEntries(
          switched.map(([name, value]) => [name, String(value) === "true"])
        ),
      };
    }
    return this.recheckSetup();
  }

  // Turning a plugin on or off loads the page again, as its tabs come or go,
  // unless that would lose unsaved changes. Then, or on the way out, it's the
  // next page that loads again.
  loadPluginPages(saved, { leaving = false } = {}) {
    if (!changesPluginPages(saved)) {
      return;
    }
    if (leaving || this.siteSettingChangeTracker.hasUnsavedChanges) {
      this.#loadNextPage(saved);
    } else {
      this.#loadPage(saved);
    }
  }

  // The reason a switch that's off can't be turned on yet, or undefined.
  needsSetup(setting) {
    return this.isOn(setting) ? undefined : this.needsSetupReasons[setting];
  }

  has(setting) {
    return setting in this.values;
  }

  isOn(setting) {
    return this.values[setting] === true;
  }

  // Turning a feature off takes it away from everyone, so it asks first.
  toggle(setting, name) {
    if (!this.isOn(setting)) {
      return this.#set(setting, true);
    }
    this.dialog.confirm({
      message: this.#confirmOffMessage(setting, name),
      confirmButtonClass: "btn-danger",
      confirmButtonLabel: "admin.new_navigation.toggle.turn_off",
      didConfirm: () => this.#set(setting, false),
    });
  }

  #confirmOffMessage(setting, name) {
    const dependents = this.dependents[setting] ?? [];
    if (!dependents.length) {
      return i18n("admin.new_navigation.toggle.confirm_off", { name });
    }
    return i18n("admin.new_navigation.toggle.confirm_off_with_dependents", {
      name,
      dependents: i18n("admin.site_settings.dependents_notice", {
        count: dependents.length,
        dependentLinks: humanizeList(dependents.map((d) => d.humanized_name)),
      }),
    });
  }

  #loadPage(saved) {
    const url = this.#urlInstead(this.router.currentRoute, saved);
    url ? DiscourseURL.redirectTo(url) : reload();
  }

  // The server has no pages for a plugin that's off, so its feature's opens
  // instead.
  #urlInstead(route, saved) {
    const found = featureTabForRoute(route);
    if (found?.tab.route && pluginTurned(false, found.tab, saved)) {
      return featurePath(found.item.id);
    }
  }

  // The sidebar's links don't look at `requiresRefresh`. A filter in the address
  // or a click that was called off is a route change too, on the same page.
  #loadNextPage(saved) {
    const waiting = this.#switched;
    this.#switched = { ...waiting, ...saved };
    if (waiting) {
      return;
    }
    this.router.on("routeWillChange", (transition) => {
      const url = this.#urlInstead(transition.to, this.#switched);
      // With unsaved changes, the page asks about those first.
      if (url && !this.siteSettingChangeTracker.hasUnsavedChanges) {
        transition.abort();
        DiscourseURL.redirectTo(url);
      }
    });
    const { pathname } = window.location;
    this.router.on("routeDidChange", () => {
      if (window.location.pathname !== pathname) {
        this.#loadPage(this.#switched);
      }
    });
  }

  async #loadNeedsSetup() {
    const off = Object.keys(this.values).filter((name) => !this.values[name]);
    if (!off.length) {
      return;
    }
    try {
      const result = await ajax("/admin/features/setup.json", {
        data: { settings: off },
      });
      this.needsSetupReasons = result.needs_setup;
    } catch {
      // Without it every switch can be tried; the server still refuses.
    }
  }

  async #set(setting, value) {
    const previous = this.isOn(setting);
    this.values = { ...this.values, [setting]: value };
    try {
      await SiteSetting.update(setting, value);
      this.session.requiresRefresh = true;
      this.appEvents.trigger("site-settings:saved", {
        [setting]: String(value),
      });
      if (!value) {
        // Turning one off can leave it unable to come back on (e.g. a
        // dependency that was removed while it ran).
        await this.#loadNeedsSetup();
      }
      this.loadPluginPages({ [setting]: value });
    } catch (error) {
      this.values = { ...this.values, [setting]: previous };
      popupAjaxError(error);
    }
  }
}
