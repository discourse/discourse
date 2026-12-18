import { trackedSet } from "@ember/reactive/collections";
import Service, { service } from "@ember/service";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

// A request names its settings in the URL, which the server caps.
const MAX_QUERY_LENGTH = 6000;
const PARAM_LENGTH = "&filter_names%5B%5D=".length;

function chunks(names) {
  const result = [[]];
  let length = 0;
  for (const name of names) {
    const cost = PARAM_LENGTH + name.length;
    if (length + cost > MAX_QUERY_LENGTH && result.at(-1).length) {
      result.push([]);
      length = 0;
    }
    result.at(-1).push(name);
    length += cost;
  }
  return result.filter((chunk) => chunk.length);
}

// Spike: the site settings behind feature cards and pages. A hub loads its
// features' settings in one request (a few for the largest hubs), and the
// feature pages it leads to reuse them. Only admins can read site settings.
export default class AdminFeatureSettings extends Service {
  @service adminSiteSettingStore;
  @service currentUser;

  #loaded = trackedSet();
  #requests = new Map();

  // `refresh` asks the server again for settings it already answered.
  load(names, { refresh = false } = {}) {
    if (!this.currentUser?.admin) {
      return Promise.resolve();
    }

    const wanted = names.filter(
      (name) =>
        !this.#requests.has(name) && (refresh || !this.#loaded.has(name))
    );
    for (const chunk of chunks(wanted)) {
      const request = this.#fetch(chunk);
      chunk.forEach((name) => this.#requests.set(name, request));
    }

    return Promise.all([
      ...new Set(names.map((name) => this.#requests.get(name)).filter(Boolean)),
    ]);
  }

  isLoaded(names) {
    return names.every((name) => this.#loaded.has(name));
  }

  get(name) {
    return this.#loaded.has(name)
      ? this.adminSiteSettingStore.get(name)
      : undefined;
  }

  // The settings the site has, in the order asked for.
  find(names) {
    return names.map((name) => this.get(name)).filter(Boolean);
  }

  // Until the server answers, every placed setting is assumed to exist.
  count(names) {
    return this.isLoaded(names) ? this.find(names).length : names.length;
  }

  changedCount(names) {
    return this.find(names).filter((setting) => setting.overridden).length;
  }

  // "12 settings", or "12 settings · 3 changed".
  summary(names) {
    const count = this.count(names);
    if (!count) {
      return null;
    }
    const settings = i18n("admin.new_navigation.card.settings", { count });
    const changed = this.changedCount(names);
    return changed
      ? i18n("admin.new_navigation.card.settings_changed", {
          settings,
          changed: i18n("admin.new_navigation.card.changed", {
            count: changed,
          }),
        })
      : settings;
  }

  async #fetch(names) {
    try {
      const result = await ajax("/admin/config/site_settings.json", {
        data: { filter_names: names },
      });
      this.adminSiteSettingStore.register(
        result.site_settings.map((setting) => SiteSetting.create(setting))
      );
      names.forEach((name) => this.#loaded.add(name));
    } catch (error) {
      popupAjaxError(error);
    } finally {
      names.forEach((name) => this.#requests.delete(name));
    }
  }
}
