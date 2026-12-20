import { trackedMap, trackedSet } from "@ember/reactive/collections";
import Service, { service } from "@ember/service";
import SiteSetting, {
  isSettingValueTrue,
} from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";

function normalize(value) {
  return (value ?? "").toLowerCase().replace(/_/g, " ").trim();
}

export default class AdminSiteSettingStore extends Service {
  @service siteSettings;

  byName = trackedMap();
  cacheVersion = 0;
  #revealed = trackedSet();

  invalidateCache() {
    this.cacheVersion++;
  }

  // Loads settings by the config endpoint's filters (`filter_names`,
  // `filter_area`, `plugin`, `categories`) and registers them.
  async load(filters) {
    const result = await ajax("/admin/config/site_settings.json", {
      data: filters,
    });
    const settings = result.site_settings.map((s) => SiteSetting.create(s));
    this.register(settings);
    return settings;
  }

  register(settings) {
    settings.forEach((setting) => {
      this.byName.set(setting.setting, setting);
    });
    this.#computeInitialReveals(settings);
  }

  get(name) {
    return this.byName.get(name);
  }

  isRevealed(setting) {
    if (this.#hasValueDependencies(setting)) {
      return this.dependenciesSatisfied(setting);
    }

    return (
      this.#revealed.has(setting.setting) || this.dependenciesSatisfied(setting)
    );
  }

  isVisible(setting, activeFilter = "") {
    const filter = normalize(activeFilter);

    if (this.#isInlineDependent(setting)) {
      return false;
    }

    if (setting.depends_behavior !== "hidden") {
      return true;
    }
    if (this.isRevealed(setting)) {
      return true;
    }
    return filter !== "" && filter === normalize(setting.setting);
  }

  inlineDependentSettings(setting) {
    return Array.from(this.byName.values()).filter(
      (dependentSetting) =>
        this.#isInlineDependent(dependentSetting) &&
        dependentSetting.depends_on?.includes(setting.setting) &&
        this.dependenciesSatisfied(dependentSetting)
    );
  }

  dependenciesSatisfied(setting) {
    if (!setting.depends_on?.length) {
      return true;
    }

    return setting.depends_on.every((name) => {
      const parent = this.byName.get(name);
      const parentValue =
        parent?.buffered?.get("value") ??
        parent?.value ??
        setting.depends_on_upcoming_change_values?.[name] ??
        this.siteSettings[name];
      const allowedValues = setting.depends_on_values?.[name];

      if (!parent && parentValue === undefined) {
        return true;
      }

      if (allowedValues) {
        return allowedValues.map(String).includes(String(parentValue));
      }

      return parent?.type === "list"
        ? !!parentValue
        : isSettingValueTrue(parentValue);
    });
  }

  reveal(name) {
    this.byName.forEach((setting) => {
      if (
        setting.depends_behavior === "hidden" &&
        setting.depends_on?.includes(name) &&
        !this.#hasValueDependencies(setting)
      ) {
        this.#revealed.add(setting.setting);
      }
    });
  }

  #computeInitialReveals(settings) {
    settings.forEach((setting) => {
      if (
        setting.depends_behavior !== "hidden" ||
        !setting.depends_on?.length
      ) {
        return;
      }
      if (this.#hasValueDependencies(setting)) {
        this.#revealed.delete(setting.setting);
      } else if (this.dependenciesSatisfied(setting)) {
        this.#revealed.add(setting.setting);
      } else {
        this.#revealed.delete(setting.setting);
      }
    });
  }

  #hasValueDependencies(setting) {
    return Object.keys(setting.depends_on_values ?? {}).length > 0;
  }

  #isInlineDependent(setting) {
    return (
      setting.depends_behavior === "hidden" &&
      setting.dependent_setting_display === "inline"
    );
  }
}
