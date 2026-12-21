// Features plugins add to the admin IA, in config/admin_features.yml or with
// `api.addAdminFeature`. The API keeps its registrations in the app bundle.
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/admin/lib/admin-ia-i18n";
import {
  adminIaBaseNavSections,
  adminIaChanged,
  adminIaData,
  adminIaUnplacedFeatures,
} from "discourse/admin/lib/admin-ia-sections";
import {
  adminFeatureRegistrations,
  registerAdminFeature,
  registerAdminFeatureTab,
  resetAdminFeatureRegistrations,
} from "discourse/lib/admin-feature-registrations";
import { ajax } from "discourse/lib/ajax";
import PreloadStore from "discourse/lib/preload-store";

let preloaded;
let added;
let loading;

/**
 * Loads the admin navigation's map, plugins' redirects and each tab's
 * settings (GET /admin/features/registry.json) once, on the first admin page
 * rather than preloaded on every page. Data already in the PreloadStore
 * (tests) is kept.
 *
 * @returns {Promise<void>}
 */
export function loadAdminFeatureData() {
  if (PreloadStore.get("adminFeatures")) {
    return Promise.resolve();
  }
  loading ??= ajax("/admin/features/registry.json")
    .then((data) => {
      for (const key of ["adminIa", "adminFeatures", "adminTabSettings"]) {
        if (!PreloadStore.get(key)) {
          PreloadStore.store(key, data[key]);
        }
      }
      preloaded = undefined;
      added = undefined;
      adminIaChanged();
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
// (preloaded as `adminTabSettings`); the JS API can list them on the tab.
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

const count = ({ features, tabs }) => features.length + tabs.length;

// Features plugins add with the JS API (or tests preload as
// `adminFeatures`); the server places those in config/admin_features.yml.
function registered() {
  // Read so callers recompute once the staff feature data arrives.
  adminIaData();
  if (!preloaded) {
    const data = PreloadStore.get("adminFeatures");
    preloaded = {
      features: (data?.features ?? []).map(feature),
      tabs: (data?.tabs ?? []).map(featureTab),
      moderatorOverviews: data?.moderatorOverviews ?? [],
    };
  }
  const registrations = adminFeatureRegistrations();
  if (
    added?.registrations !== registrations ||
    added.count !== count(registrations)
  ) {
    added = {
      registrations,
      count: count(registrations),
      features: registrations.features.map(feature),
      tabs: registrations.tabs.map(featureTab),
    };
  }
  return {
    features: [...preloaded.features, ...added.features],
    tabs: [...preloaded.tabs, ...added.tabs],
    moderatorOverviews: preloaded.moderatorOverviews,
  };
}

export function addAdminFeature(options) {
  registerAdminFeature(options);
}

// A tab a plugin adds to an existing item, e.g. "Polls" on Writing › Composer.
export function addAdminFeatureTab(options) {
  registerAdminFeatureTab(options);
}

export function resetAdminFeatures() {
  resetAdminFeatureRegistrations();
  added = undefined;
  preloaded = undefined;
  loading = undefined;
}

// Whether moderators see the feature's Overview: the server decides it with
// the feature's summary.
export function moderatorOverview(itemId) {
  return registered().moderatorOverviews.includes(itemId);
}

export function pluginFeatureTabs(itemId) {
  return registered().tabs.filter(({ item }) => item === itemId);
}

// The setting a plugin named to switch its feature (or tab) on and off.
export function pluginToggleSetting(itemId, tabId) {
  const item = registered().features.find((f) => f.item.id === itemId)?.item;
  if (!tabId) {
    return item?.toggleSetting;
  }
  const tabs = [
    ...(item?.tabs ?? []),
    ...pluginFeatureTabs(itemId).map(({ tab }) => tab),
  ];
  return tabs.find((tab) => tab.id === tabId)?.toggleSetting;
}

// The site setting that switches a feature (or one of its tabs) on and off:
// its `toggleSetting`. Settings a site doesn't have (plugin not installed) are
// skipped at runtime, so a feature only gets a toggle where it can be
// switched.
export function toggleSettingFor(itemId, tabId) {
  const placed = adminIaData().features.find((f) => f.item.id === itemId);
  const own = tabId
    ? placed?.tabs?.find((tab) => tab.id === tabId)?.toggleSetting
    : placed?.item.toggleSetting;
  return pluginToggleSetting(itemId, tabId) ?? own;
}

export function allToggleSettings() {
  const own = adminIaData()
    .features.flatMap(({ item, tabs = [] }) => [item, ...tabs])
    .map((entry) => entry.toggleSetting)
    .filter(Boolean);
  return [...new Set([...own, ...pluginToggleSettings()])];
}

// Every setting plugins named to switch a feature or tab on and off.
export function pluginToggleSettings() {
  const { features, tabs } = registered();
  return [
    ...features.flatMap(({ item }) => [item, ...item.tabs]),
    ...tabs.map(({ tab }) => tab),
  ]
    .map((entry) => entry.toggleSetting)
    .filter(Boolean);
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

const isPlaced = ({ section }) =>
  adminIaData().sections.some((s) => s.id === section);

export function pluginFeatures(sectionId) {
  return registered().features.filter(({ section }) => section === sectionId);
}

export function pluginFeatureItems(sectionId) {
  return pluginFeatures(sectionId).map(({ item }) => item);
}

// Features whose section doesn't exist; the sidebar lists their first page
// under "Other pages" so it stays reachable.
export function unplacedFeatureLinks() {
  return [
    ...adminIaUnplacedFeatures().map(({ item, tabs }) => ({
      item: { ...item, tabs: tabs ?? [] },
    })),
    ...registered().features.filter((f) => !isPlaced(f)),
  ].flatMap(({ item }) => {
    const tab = item.tabs.find((t) => t.route || t.href);
    if (!tab) {
      return [];
    }
    return {
      name: `admin_ia_feature_${item.id}`,
      route: tab.route,
      routeModels: tab.routeModels,
      href: tab.href,
      text: localizeAdminIaItem(item).name,
      icon: item.icon,
    };
  });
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
// plugins' features and tabs cover, for highlighting and for keeping placed
// plugins out of "Other pages".
export function adminIaNavSections() {
  const features = adminIaData().features;
  return adminIaBaseNavSections().map((navSection) => {
    const section = localizeAdminIaSection(navSection);
    const inSection = features.filter((f) => f.section === section.id);
    const placedItems = inSection
      .filter(({ item }) => item.plugin)
      .map(({ item, tabs }) => ({ ...item, tabs: tabs ?? [] }));
    const placedTabs = inSection
      .filter(({ item }) => !item.plugin)
      .flatMap(({ tabs }) => (tabs ?? []).filter((tab) => tab.plugin));
    const pluginTabs = registered().tabs.filter(
      (t) => t.section === section.id
    );
    const items = navItems(section, pluginTabs);
    const addedItems = [...placedItems, ...pluginFeatureItems(section.id)];
    const addedTabs = [...placedTabs, ...pluginTabs.map((t) => t.tab)];
    const tabs = [...addedItems.flatMap((item) => item.tabs), ...addedTabs];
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
        ...addedItems.map((item) => item.plugin).filter(Boolean),
        ...addedTabs.map((tab) => tab.plugin).filter(Boolean),
      ],
    };
  });
}
