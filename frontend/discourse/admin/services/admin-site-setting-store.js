import { trackedMap, trackedSet } from "@ember/reactive/collections";
import Service, { service } from "@ember/service";
import { isSettingValueTrue } from "discourse/admin/models/site-setting";

function meetsDependency(value, type, allowedValues) {
  if (allowedValues) {
    return allowedValues.map(String).includes(String(value));
  }

  return type === "list" ? !!value : isSettingValueTrue(value);
}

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

      if (!parent && parentValue === undefined) {
        return true;
      }

      return meetsDependency(
        parentValue,
        parent?.type,
        setting.depends_on_values?.[name]
      );
    });
  }

  // The dependents that apply with the saved value but not the pending one.
  // The server lists them, so dependents on other pages count too.
  unmetDependents(setting) {
    if (!setting.dependents?.length || !setting.hasPendingChanges) {
      return [];
    }

    const pending = setting.buffered.get("value");
    return setting.dependents.filter(
      (dependent) =>
        meetsDependency(
          setting.value,
          setting.type,
          dependent.depends_on_values
        ) &&
        !meetsDependency(pending, setting.type, dependent.depends_on_values)
    );
  }

  // A dependent that only shows once the settings it depends on allow it.
  isHidden(setting) {
    return (
      setting.depends_behavior === "hidden" &&
      !this.dependenciesSatisfied(setting)
    );
  }

  // A setting shown while a setting it depends on leaves it out of effect.
  isNotInEffect(setting) {
    return (
      setting.depends_behavior !== "hidden" &&
      !this.dependenciesSatisfied(setting)
    );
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
