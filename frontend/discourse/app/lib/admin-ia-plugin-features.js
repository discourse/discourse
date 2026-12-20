// Spike: features plugins add to the admin IA in config/admin_features.yml.
// Lives in the app bundle so the sidebar can place them.
import { localizeAdminIaSection } from "discourse/lib/admin-ia-i18n";
import {
  adminIaCardToggles,
  adminIaCoreSections,
  adminIaData,
  adminIaNavCoreSections,
  resetAdminIaCore,
} from "discourse/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
import PreloadStore from "discourse/lib/preload-store";

let preloaded;
let loading;

const KEYS = ["adminIa", "adminFeatures", "adminTabSettings"];

/**
 * Loads the admin navigation (core's map and what plugins declare) and each
 * tab's settings (GET /admin/features/registry.json) once, unless an admin
 * page's first load carried them. Data already in the PreloadStore (tests)
 * is kept.
 *
 * @returns {Promise<void>}
 */
export function loadAdminFeatureData() {
  if (KEYS.every((key) => PreloadStore.get(key))) {
    return Promise.resolve();
  }
  loading ??= ajax("/admin/features/registry.json")
    .then((data) => {
      for (const key of KEYS) {
        if (!PreloadStore.get(key)) {
          PreloadStore.store(key, data[key]);
        }
      }
      preloaded = undefined;
      resetAdminIaCore();
      adminIaData.version++;
    })
    .finally(() => (loading = undefined));
  return loading;
}

// `settings` lists site setting names (shown as common) or is an object of
// levels: `{ common, advanced, legacy }`.
export function settingLevels(settings) {
  return Array.isArray(settings) ? { common: settings } : (settings ?? {});
}

// Bundled plugins place settings with `admin_tab` in their settings.yml
// (preloaded as `adminTabSettings`); a tab can also list them itself.
function placedSettings(itemId, tab) {
  return (
    tab.settings ??
    PreloadStore.get("adminTabSettings")?.[`${itemId}/${tab.id}`]
  );
}

const pluginTab = (itemId, tab) => ({
  ...tab,
  hasSettings: Object.values(settingLevels(placedSettings(itemId, tab))).some(
    (s) => s.length
  ),
});

function feature({ section, after, before, item, tabs = [] }) {
  const pluginTabs = tabs.map((tab) => pluginTab(item.id, tab));
  return {
    section,
    after,
    before,
    item: {
      ...item,
      moderator: item.moderator || pluginTabs.some((tab) => tab.moderator),
      tabs: pluginTabs,
    },
  };
}

const featureTab = ({ section, item, after, before, tab }) => ({
  section,
  item,
  after,
  before,
  tab: pluginTab(item, tab),
});

// Features plugins declare in config/admin_features.yml (loaded for staff,
// enabled or not).
function registered() {
  // Read so callers recompute once the staff feature data arrives.
  // eslint-disable-next-line no-unused-expressions
  adminIaData.version;
  if (!preloaded) {
    const data = PreloadStore.get("adminFeatures");
    preloaded = {
      features: (data?.features ?? []).map(feature),
      tabs: (data?.tabs ?? []).map(featureTab),
      moderatorOverviews: data?.moderatorOverviews ?? [],
    };
  }
  return preloaded;
}

export function resetAdminFeatures() {
  preloaded = undefined;
  loading = undefined;
  resetAdminIaCore();
}

// Whether moderators see the feature's Overview: the server decides it with
// the feature's summary.
export function moderatorOverview(itemId) {
  return registered().moderatorOverviews.includes(itemId);
}

export function pluginFeatureTabs(itemId) {
  return registered().tabs.filter(({ item }) => item === itemId);
}

// Every feature, core's and plugins', with its own tabs.
const allItems = () => [
  ...registered().features.map(({ item }) => item),
  ...adminIaCoreSections().flatMap((section) => section.items),
];

/**
 * The site setting that switches a feature (or one of its tabs) on and off:
 * `toggle_setting` in config/admin_features.yml, core's or a plugin's.
 * Settings a site doesn't have (plugin not installed) are skipped at
 * runtime, so a feature only gets a toggle where it can be switched.
 *
 * @param {string} itemId
 * @param {string} [tabId]
 * @returns {string|undefined}
 */
export function toggleSettingFor(itemId, tabId) {
  const items = allItems().filter((item) => item.id === itemId);
  if (!tabId) {
    return items.find((item) => item.toggleSetting)?.toggleSetting;
  }
  return [
    ...items.flatMap((item) => item.tabs ?? []),
    ...pluginFeatureTabs(itemId).map(({ tab }) => tab),
  ].find((tab) => tab.id === tabId && tab.toggleSetting)?.toggleSetting;
}

// Every setting that switches a feature, a tab or a card (`card_toggles`) on
// and off.
export function allToggleSettings() {
  return [
    ...new Set(
      [
        ...allItems().flatMap((item) => [item, ...(item.tabs ?? [])]),
        ...registered().tabs.map(({ tab }) => tab),
      ]
        .map((entry) => entry.toggleSetting)
        .concat(adminIaCardToggles())
        .filter(Boolean)
    ),
  ];
}

// Places `{ after, entry }`s into `list` after the entry with id `after` (or
// `{ before, entry }`s before the entry with id `before`), following chains
// (b after a, a after core) whatever the order they come in; the rest go at
// the end.
export function placeAfter(list, entries) {
  let pending = entries;
  while (pending.length) {
    const ready = pending.filter(({ after, before }) => {
      const anchor = after ?? before;
      return !anchor || list.some((x) => x.id === anchor);
    });
    if (!ready.length) {
      break;
    }
    ready.forEach(({ after, before, entry }) => {
      if (before) {
        list.splice(
          list.findIndex((x) => x.id === before),
          0,
          entry
        );
        return;
      }
      const index = list.findIndex((x) => x.id === after);
      index === -1 ? list.push(entry) : list.splice(index + 1, 0, entry);
    });
    pending = pending.filter((e) => !ready.includes(e));
  }
  pending.forEach(({ entry }) => list.push(entry));
  return list;
}

export function pluginFeatures(sectionId) {
  return registered().features.filter(({ section }) => section === sectionId);
}

export function pluginFeatureItems(sectionId) {
  return pluginFeatures(sectionId).map(({ item }) => item);
}

// A nav section's items, with the features plugins add (in place) and the core
// items that only plugins give tabs to (kept only when some do).
function navItems(section, pluginTabs) {
  const items = section.items.map((item) => {
    const extra = pluginTabs.filter((t) => t.item === item.id);
    return extra.length
      ? {
          ...item,
          empty: false,
          moderator: item.moderator || extra.some((t) => t.tab.moderator),
        }
      : item;
  });
  return placeAfter(
    items,
    pluginFeatures(section.id).map(({ after, before, item }) => ({
      after,
      before,
      entry: item,
    }))
  ).filter((item) => item.shortcut || (!item.empty && item.tabs?.length !== 0));
}

// The sidebar's sections, with their items, and the routes and plugins that
// added features cover, for highlighting.
export function adminIaNavSections() {
  return adminIaNavCoreSections().map((navSection) => {
    const section = localizeAdminIaSection(navSection);
    const pluginTabs = registered().tabs.filter(
      (t) => t.section === section.id
    );
    const items = navItems(section, pluginTabs);
    const tabs = [
      ...pluginFeatureItems(section.id).flatMap((item) => item.tabs),
      ...pluginTabs.map((t) => t.tab),
    ];
    if (!tabs.length) {
      return { ...section, items };
    }

    return {
      ...section,
      items,
      moderator: section.moderator || tabs.some((tab) => tab.moderator),
      routes: [
        ...section.routes,
        ...tabs.map((tab) => tab.route).filter(Boolean),
      ],
      // Tabs that open a route for given models (an AI module's editor):
      // the page is theirs only for those models.
      routeTargets: tabs.filter((tab) => tab.route && tab.routeModels),
      plugins: [
        ...section.plugins,
        ...pluginFeatureItems(section.id)
          .map((item) => item.plugin)
          .filter(Boolean),
        ...pluginTabs.map((t) => t.tab.plugin).filter(Boolean),
      ],
    };
  });
}
