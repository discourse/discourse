import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { ADMIN_IA_TOGGLES } from "discourse/admin/lib/admin-ia-toggles";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

// Spike: current values of the settings that switch features on and off,
// loaded once, changed through the normal site setting update.
export default class AdminFeatureToggles extends Service {
  @service session;

  @tracked values = {};

  #loading;

  load() {
    this.#loading ??= ajax("/admin/config/site_settings.json", {
      data: { filter_names: Object.values(ADMIN_IA_TOGGLES) },
    })
      .then((result) => {
        this.values = Object.fromEntries(
          result.site_settings
            .filter((s) => s.type === "bool")
            .map((s) => [s.setting, String(s.value) === "true"])
        );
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

  async toggle(setting) {
    const previous = this.isOn(setting);
    this.values = { ...this.values, [setting]: !previous };
    try {
      await SiteSetting.update(setting, !previous);
      this.session.requiresRefresh = true;
    } catch (error) {
      this.values = { ...this.values, [setting]: previous };
      popupAjaxError(error);
    }
  }
}
