import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import {
  changesPluginPages,
  pluginTurned,
} from "discourse/admin/lib/admin-ia-registry";
import {
  isChangeOn,
  switchableChanges,
  switchChange,
} from "discourse/admin/lib/upcoming-change-switch";
import SiteSetting from "discourse/admin/models/site-setting";
import { reload } from "discourse/helpers/page-reloader";
import {
  allToggleChanges,
  allToggleSettings,
} from "discourse/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import { humanizeList } from "discourse/lib/text";
import DiscourseURL from "discourse/lib/url";
import { i18n } from "discourse-i18n";

// Spike: current values of the settings that switch features on and off,
// loaded once, changed through the normal site setting update (or, for a
// feature that is an upcoming change, as the Upcoming changes page does). A switch
// that's off and can't be turned on yet (its setting's validation refuses,
// e.g. a login provider without credentials) "needs setup".
export default class AdminFeatureToggles extends Service {
  @service adminSiteSettingStore;
  @service appEvents;
  @service dialog;
  @service router;
  @service session;
  @service site;
  @service siteSettingChangeTracker;
  @service siteSettings;
  @service toasts;

  @tracked values = {};
  @tracked needsSetupReasons = {};

  // The settings each switch's setting leaves out of effect when it's off.
  dependents = {};

  // Switches the site can't use (`disabled`, e.g. not in its plan), by name.
  #locked = new Map();
  #changes = new Map();
  #loading;
  #failed = false;

  // The page's own content may fail for the same reason and say so in place,
  // so a failure here doesn't cover it with a dialog.
  load() {
    this.#failed = false;
    this.#loading ??= Promise.all([
      ajax("/admin/config/site_settings.json", {
        data: { filter_names: allToggleSettings() },
      }),
      this.#loadChanges(),
    ])
      .then(([result]) => {
        const bools = result.site_settings.filter((s) => s.type === "bool");
        this.#locked = new Map(
          [...bools, ...this.#changes.values()]
            .filter((s) => s.disabled)
            .map((s) => [s.setting, SiteSetting.create(s)])
        );
        this.values = Object.fromEntries([
          ...bools.map((s) => [s.setting, String(s.value) === "true"]),
          ...[...this.#changes].map(([name, change]) => [
            name,
            isChangeOn(change),
          ]),
        ]);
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
    if (changesPluginPages(settings)) {
      this.session.requiresRefresh = true;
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
  // unless that would lose unsaved changes. Saved on the way out, it's the next
  // page that loads again.
  loadPluginPages(saved, { leaving = false } = {}) {
    if (
      !changesPluginPages(saved) ||
      this.siteSettingChangeTracker.hasUnsavedChanges
    ) {
      return;
    }
    if (!leaving) {
      const url = this.#urlInstead(this.router.currentRoute, saved);
      url ? DiscourseURL.redirectTo(url) : reload();
      return;
    }
    const leave = (transition) => {
      const url = this.#urlInstead(transition.to, saved);
      if (url) {
        transition.abort();
        DiscourseURL.redirectTo(url);
      }
    };
    // Asking what to do with the changes aborted the way out, which counts as a
    // route change too.
    const arrived = ({ isAborted }) => {
      if (!isAborted) {
        this.router.off("routeWillChange", leave);
        this.router.off("routeDidChange", arrived);
        reload();
      }
    };
    this.router.on("routeWillChange", leave);
    this.router.on("routeDidChange", arrived);
  }

  // The reason a switch that's off can't be turned on yet, or undefined.
  needsSetup(setting) {
    return this.isOn(setting) ? undefined : this.needsSetupReasons[setting];
  }

  // What a switch, on or off, is missing. One that's on can lose what it needs
  // later: the feature then does nothing.
  missingSetup(setting) {
    return this.needsSetupReasons[setting];
  }

  // On, with everything it needs still there.
  isSetUp(setting) {
    return this.isOn(setting) && !this.missingSetup(setting);
  }

  has(setting) {
    return setting in this.values;
  }

  isOn(setting) {
    return this.values[setting] === true;
  }

  // The setting of a switch the site can't use, as the server sent it.
  lockedSetting(setting) {
    return this.has(setting) ? this.#locked.get(setting) : undefined;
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

  async #loadChanges() {
    const names = allToggleChanges();
    if (names.length) {
      const changes = await switchableChanges();
      this.#changes = new Map(
        changes
          .filter(({ setting }) => names.includes(setting))
          .map((change) => [change.setting, change])
      );
    }
  }

  async #loadNeedsSetup() {
    const settings = Object.keys(this.values).filter(
      (name) => !this.#changes.has(name)
    );
    if (!settings.length) {
      return;
    }
    try {
      const result = await ajax("/admin/features/setup.json", {
        data: { settings },
      });
      this.needsSetupReasons = result.needs_setup;
    } catch {
      // Without it every switch can be tried; the server still refuses.
    }
  }

  // The server has no pages for a plugin that was turned off, so its feature's
  // opens instead.
  #urlInstead(route, saved) {
    const found = featureTabForRoute(route);
    if (found?.tab.route && pluginTurned(false, found.tab, saved)) {
      return `/admin/features/${found.item.id}`;
    }
  }

  async #set(setting, value) {
    const previous = this.isOn(setting);
    this.values = { ...this.values, [setting]: value };
    try {
      const change = this.#changes.get(setting);
      if (change) {
        await switchChange(change, value, this.site);
      } else {
        await SiteSetting.update(setting, value);
      }
      // What the page says about the feature follows its switch.
      if (setting in this.siteSettings) {
        this.siteSettings[setting] = value;
      }
      this.adminSiteSettingStore.switched(setting, value);
      this.session.requiresRefresh = true;
      this.appEvents.trigger("site-settings:saved", {
        [setting]: String(value),
      });
      // It may be what another feature needs, or be unable to come back on
      // (e.g. a dependency that was removed while it ran).
      await this.#loadNeedsSetup();
      this.loadPluginPages({ [setting]: value });
    } catch (error) {
      this.values = { ...this.values, [setting]: previous };
      popupAjaxError(error);
    }
  }
}
