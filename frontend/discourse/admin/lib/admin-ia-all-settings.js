import {
  adminIaSections,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { i18n } from "discourse-i18n";

// Spike: All settings, grouped by where each setting lives in the new IA.

export function levelOptions() {
  return ["all", "common", "advanced", "form", "legacy"].map((id) => ({
    id,
    name: i18n(`admin.new_navigation.all_settings.levels.${id}`),
  }));
}

export function settingHomes() {
  const homes = new Map();
  for (const section of adminIaSections()) {
    for (const item of section.items) {
      for (const tab of item.tabs ?? []) {
        const levels = tabSettings(item, tab);
        const title = [
          section.name,
          item.name,
          item.tabs.length > 1 ? tab.name : null,
        ]
          .filter(Boolean)
          .join(" › ");
        for (const [level, names] of Object.entries(levels)) {
          for (const name of names) {
            homes.set(name, { level, title, order: homes.size });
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
      const url = `/admin/features/${section.id}/${item.id}/${tab.id}`;
      return { name, names, section, item, tab, url };
    }
  }
}

// Groups settings for AdminFilteredSiteSettings. With "all levels", legacy
// settings only show when they've been changed from their default. `names`
// limits the result to those settings (e.g. one tab's).
export function groupAllSettings(settings, level = "all", names = null) {
  const groups = new Map();
  const homes = settingHomes();
  let hiddenLegacy = 0;

  for (const setting of settings) {
    if (names && !names.has(setting.setting)) {
      continue;
    }
    const home = homes.get(setting.setting) ?? {
      level: "advanced",
      title: i18n("admin.new_navigation.all_settings.no_other_home"),
      order: Infinity,
    };
    if (level !== "all" && home.level !== level) {
      continue;
    }
    if (level === "all" && home.level === "legacy" && !isOverridden(setting)) {
      hiddenLegacy++;
      continue;
    }
    if (!groups.has(home.title)) {
      groups.set(home.title, {
        name: home.title,
        nameKey: home.title,
        order: home.order,
        siteSettings: [],
      });
    }
    groups.get(home.title).siteSettings.push(setting);
  }

  return {
    groups: [...groups.values()].sort((a, b) => a.order - b.order),
    hiddenLegacy,
  };
}
