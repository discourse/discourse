import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { ADMIN_IA_SETTINGS } from "discourse/admin/lib/admin-ia-settings";
import { i18n } from "discourse-i18n";

// Spike: All settings, grouped by where each setting lives in the new IA.

export function levelOptions() {
  return ["all", "common", "advanced", "form", "legacy"].map((id) => ({
    id,
    name: i18n(`admin.new_navigation.all_settings.levels.${id}`),
  }));
}

let homes;
function settingHomes() {
  if (homes) {
    return homes;
  }
  homes = new Map();
  for (const section of ADMIN_IA_SECTIONS) {
    for (const item of section.items) {
      for (const tab of item.tabs ?? []) {
        const levels = ADMIN_IA_SETTINGS[`${item.id}/${tab.id}`] ?? {};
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

// Groups settings for AdminFilteredSiteSettings. With "all levels", legacy
// settings only show when they've been changed from their default.
export function groupAllSettings(settings, level = "all") {
  const groups = new Map();
  let hiddenLegacy = 0;

  for (const setting of settings) {
    const home = settingHomes().get(setting.setting) ?? {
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
