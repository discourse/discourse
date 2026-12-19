import {
  adminIaSections,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { i18n } from "discourse-i18n";

// Spike: All settings, grouped by the feature each setting lives in, with
// the feature page's tabs as subheadings.

export function settingHomes() {
  const homes = new Map();
  for (const section of adminIaSections()) {
    for (const item of section.items) {
      const tabs = item.tabs ?? [];
      tabs.forEach((tab, tabIndex) => {
        const levels = tabSettings(item, tab);
        const label = [item.name, tabs.length > 1 ? tab.name : null]
          .filter(Boolean)
          .join(" › ");
        const key = `${item.id}/${tab.id}`;
        for (const [level, names] of Object.entries(levels)) {
          const legacy = level === "legacy";
          for (const name of names) {
            homes.set(name, {
              key,
              level,
              label,
              url: `/admin/features/${section.id}/${key}`,
              section: section.name,
              order: homes.size,
              feature: item.id,
              featureLabel: item.name,
              subheading: legacy ? "legacy" : tab.id,
              subheadingLabel: legacy
                ? i18n("admin.new_navigation.all_settings.legacy")
                : tab.name,
              subheadingOrder: legacy ? tabs.length : tabIndex,
              // A feature page with tabs shows them as subheadings; legacy
              // settings always get theirs.
              showSubheading: legacy || tabs.length > 1,
            });
          }
        }
      });
    }
  }
  return homes;
}

const isOverridden = (setting) =>
  String(setting.value ?? "") !== String(setting.default ?? "");

// A tab's settings (all levels), title and place, from an `item/tab` key;
// an `item` key is the whole feature (from its Advanced tab).
export function tabFilter(key) {
  const [itemId, tabId] = (key ?? "").split("/");
  for (const section of adminIaSections()) {
    const item = section.items.find((i) => i.id === itemId && !i.shortcut);
    if (item && tabId === undefined && item.tabs?.length) {
      const name = [section.name, item.name].join(" › ");
      const names = new Set(
        item.tabs.flatMap((t) => Object.values(tabSettings(item, t)).flat())
      );
      const url = `/admin/features/${section.id}/${item.id}`;
      // "Back" returns to the Advanced tab that links here.
      const tab = item.tabs.find((t) => t.advanced) ?? item.tabs[0];
      return { name, names, section, item, tab, url };
    }
    const tab = item?.tabs?.find((t) => t.id === tabId);
    if (tab) {
      const name = [section.name, item.name, tab.name].join(" › ");
      const names = new Set(Object.values(tabSettings(item, tab)).flat());
      const url = `/admin/features/${section.id}/${item.id}/${tab.id}`;
      return { name, names, section, item, tab, url };
    }
  }
}

// Groups settings by their feature, in IA order, homeless last. Unchanged
// legacy settings are left out (and counted) unless `includeLegacy`, as when
// searching. `names` limits the result to those settings (e.g. one tab's).
export function groupAllSettings(
  settings,
  { includeLegacy = false, names = null } = {}
) {
  const groups = new Map();
  const homes = settingHomes();
  let hiddenLegacy = 0;

  for (const setting of settings) {
    if (names && !names.has(setting.setting)) {
      continue;
    }
    const home = homes.get(setting.setting) ?? NO_HOME();
    if (home.level === "legacy" && !includeLegacy && !isOverridden(setting)) {
      hiddenLegacy++;
      continue;
    }
    if (!groups.has(home.feature)) {
      groups.set(home.feature, {
        nameKey: home.feature,
        name: home.featureLabel,
        section: home.section,
        order: home.order,
        siteSettings: [],
      });
    }
    groups.get(home.feature).siteSettings.push(setting);
  }

  return {
    groups: [...groups.values()].sort((a, b) => a.order - b.order),
    hiddenLegacy,
  };
}

// A feature group's settings under its subheadings: the feature page's tabs
// in order, then Legacy. Settings keep their order (e.g. match strength)
// within a subheading.
export function settingSubheadings(siteSettings, homes = settingHomes()) {
  const subheadings = new Map();
  for (const setting of siteSettings) {
    const home = homes.get(setting.setting) ?? NO_HOME();
    if (!subheadings.has(home.subheading)) {
      subheadings.set(home.subheading, {
        key: home.subheading,
        name: home.showSubheading ? home.subheadingLabel : null,
        order: home.subheadingOrder,
        siteSettings: [],
      });
    }
    subheadings.get(home.subheading).siteSettings.push(setting);
  }
  return [...subheadings.values()].sort((a, b) => a.order - b.order);
}

const NO_HOME = () => ({
  key: "no-other-home",
  level: "advanced",
  label: i18n("admin.new_navigation.all_settings.no_other_home"),
  section: null,
  order: Infinity,
  feature: "no-other-home",
  featureLabel: i18n("admin.new_navigation.all_settings.no_other_home"),
  subheading: "no-other-home",
  subheadingOrder: 0,
  showSubheading: false,
});
