import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { allToggleSettings } from "discourse/admin/lib/admin-ia-toggles";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

// Spike: current values of the settings that switch features on and off,
// loaded once, changed through the normal site setting update. A switch
// that's off and can't be turned on yet (its setting's validation refuses,
// e.g. a login provider without credentials) "needs setup".
export default class AdminFeatureToggles extends Service {
  @service dialog;
  @service session;

  @tracked values = {};
  @tracked needsSetupReasons = {};

  #loading;

  load() {
    this.#loading ??= ajax("/admin/config/site_settings.json", {
      data: { filter_names: allToggleSettings() },
    })
      .then((result) => {
        this.values = Object.fromEntries(
          result.site_settings
            .filter((s) => s.type === "bool")
            .map((s) => [s.setting, String(s.value) === "true"])
        );
        return this.#loadNeedsSetup();
      })
      .catch(popupAjaxError);
    return this.#loading;
  }

  // Saving settings can give a switch that needs setup what it was missing
  // (a login provider's credentials), so it asks again.
  recheckSetup() {
    if (Object.keys(this.needsSetupReasons).length) {
      return this.#loadNeedsSetup();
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
      message: i18n("admin.new_navigation.toggle.confirm_off", { name }),
      confirmButtonClass: "btn-danger",
      confirmButtonLabel: "admin.new_navigation.toggle.turn_off",
      didConfirm: () => this.#set(setting, false),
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
      if (!value) {
        // Turning one off can leave it unable to come back on (e.g. a
        // dependency that was removed while it ran).
        await this.#loadNeedsSetup();
      }
    } catch (error) {
      this.values = { ...this.values, [setting]: previous };
      popupAjaxError(error);
    }
  }
}
