import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import {
  adminIaSections,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { i18n } from "discourse-i18n";

// All settings, grouped by where each setting lives in the new navigation.

export function settingHomes() {
  const homes = new Map();
  for (const section of adminIaSections()) {
    for (const item of section.items) {
      for (const tab of item.tabs ?? []) {
        const levels = tabSettings(item, tab);
        const label = [item.name, item.tabs.length > 1 ? tab.name : null]
          .filter(Boolean)
          .join(" › ");
        const key = `${item.id}/${tab.id}`;
        const url = featurePath(item.id, tab.id);
        for (const [level, names] of Object.entries(levels)) {
          for (const name of names) {
            homes.set(name, {
              key,
              level,
              label,
              url,
              section: section.name,
              order: homes.size,
            });
          }
        }
      }
    }
  }
  return homes;
}

const isOverridden = (setting) =>
  String(setting.value ?? "") !== String(setting.default ?? "");

// A tab's settings (all levels), title and place, from an `item/tab` key.
export function tabFilter(key) {
  const [itemId, tabId] = (key ?? "").split("/");
  for (const section of adminIaSections()) {
    const item = section.items.find((i) => i.id === itemId && !i.shortcut);
    const tab = item?.tabs?.find((t) => t.id === tabId);
    if (tab) {
      const name = [section.name, item.name, tab.name].join(" › ");
      const names = new Set(Object.values(tabSettings(item, tab)).flat());
      const url = featurePath(item.id, tab.id);
      return { name, names, section, item, tab, url };
    }
  }
}

// Groups settings by their tab, in IA order, homeless last. Unchanged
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
    const home = homes.get(setting.setting) ?? {
      key: "no-other-home",
      level: "advanced",
      label: i18n("admin.new_navigation.all_settings.no_other_home"),
      section: null,
      order: Infinity,
    };
    if (home.level === "legacy" && !includeLegacy && !isOverridden(setting)) {
      hiddenLegacy++;
      continue;
    }
    if (!groups.has(home.key)) {
      groups.set(home.key, {
        nameKey: home.key,
        name: home.label,
        section: home.section,
        order: home.order,
        siteSettings: [],
      });
    }
    groups.get(home.key).siteSettings.push(setting);
  }

  return {
    groups: [...groups.values()].sort((a, b) => a.order - b.order),
    hiddenLegacy,
  };
}
