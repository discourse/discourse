import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { allToggleSettings } from "discourse/admin/lib/admin-ia-toggles";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

// Spike: current values of the settings that switch features on and off,
// loaded once, changed through the normal site setting update.
export default class AdminFeatureToggles extends Service {
  @service adminSiteSettingStore;
  @service dialog;
  @service session;

  @tracked values = {};
  @tracked loaded = false;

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
        this.loaded = true;
      })
      .catch(popupAjaxError);
    return this.#loading;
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

  async #set(setting, value) {
    const previous = this.isOn(setting);
    this.values = { ...this.values, [setting]: value };
    try {
      await SiteSetting.update(setting, value);
      this.session.requiresRefresh = true;
      // Keeps "N changed" counts right: they read the loaded setting.
      this.adminSiteSettingStore.get(setting)?.set("value", String(value));
    } catch (error) {
      this.values = { ...this.values, [setting]: previous };
      popupAjaxError(error);
    }
  }
}
