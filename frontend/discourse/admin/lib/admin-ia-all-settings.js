import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import {
  adminIaSections,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { i18n } from "discourse-i18n";

// All settings, grouped by the feature each setting lives in, with the
// feature page's tabs as subheadings. Legacy settings sit in one final group,
// under the features they belong to.

const LEGACY_GROUP = "legacy";
const NO_HOME_GROUP = "no-other-home";

// Settings without a feature come after the features, Legacy last.
const NO_HOME_ORDER = Number.MAX_SAFE_INTEGER - 1;
const LEGACY_ORDER = Number.MAX_SAFE_INTEGER;

// Settings keep their place while their tab is left out (their plugin is off),
// without a `url` to it.
export function settingHomes() {
  const homes = new Map();
  const shownTabs = new Set(
    adminIaSections()
      .flatMap((section) => section.items)
      .flatMap((item) => (item.tabs ?? []).map((tab) => `${item.id}/${tab.id}`))
  );
  for (const section of adminIaSections({ everyTab: true })) {
    for (const item of section.items) {
      const tabs = item.tabs ?? [];
      tabs.forEach((tab, tabIndex) => {
        const label = [item.name, tabs.length > 1 ? tab.name : null]
          .filter(Boolean)
          .join(" › ");
        const url = shownTabs.has(`${item.id}/${tab.id}`)
          ? featurePath(item.id, tab.id)
          : null;
        for (const [level, names] of Object.entries(tabSettings(item, tab))) {
          const legacy = level === "legacy";
          for (const name of names) {
            homes.set(name, {
              label,
              url,
              group: legacy
                ? legacyGroup()
                : {
                    nameKey: item.id,
                    name: item.name,
                    section: section.name,
                    order: homes.size,
                  },
              subheading: legacy
                ? { key: item.id, name: item.name, order: homes.size }
                : {
                    key: tab.id,
                    name: tabs.length > 1 ? tab.name : null,
                    order: tabIndex,
                  },
            });
          }
        }
      });
    }
  }
  return homes;
}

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

// Groups settings by their feature, in IA order, then the homeless ones, then
// Legacy. `names` limits the result to those settings (e.g. one tab's).
export function groupAllSettings(
  settings,
  { homes = settingHomes(), names = null } = {}
) {
  const groups = new Map();
  for (const setting of settings) {
    if (names && !names.has(setting.setting)) {
      continue;
    }
    const { group } = homes.get(setting.setting) ?? noHome();
    if (!groups.has(group.nameKey)) {
      groups.set(group.nameKey, { ...group, siteSettings: [] });
    }
    groups.get(group.nameKey).siteSettings.push(setting);
  }
  return sorted(groups);
}

// A group's settings under its subheadings: the feature page's tabs in order,
// or in Legacy the features. Settings keep their order (e.g. match strength)
// within a subheading.
export function settingSubheadings(siteSettings, homes = settingHomes()) {
  const subheadings = new Map();
  for (const setting of siteSettings) {
    const { subheading } = homes.get(setting.setting) ?? noHome();
    if (!subheadings.has(subheading.key)) {
      subheadings.set(subheading.key, { ...subheading, siteSettings: [] });
    }
    subheadings.get(subheading.key).siteSettings.push(setting);
  }
  return sorted(subheadings);
}

const sorted = (groups) =>
  [...groups.values()].sort((a, b) => a.order - b.order);

const legacyGroup = () => ({
  nameKey: LEGACY_GROUP,
  name: i18n("admin.new_navigation.all_settings.legacy"),
  section: null,
  order: LEGACY_ORDER,
});

const noHome = () => ({
  group: {
    nameKey: NO_HOME_GROUP,
    name: i18n("admin.new_navigation.all_settings.no_other_home"),
    section: null,
    order: NO_HOME_ORDER,
  },
  subheading: { key: NO_HOME_GROUP, name: null, order: 0 },
});
