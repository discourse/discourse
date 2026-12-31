// The admin navigation's data the server sends (see AdminFeatureData), with
// plugins' features and tabs already placed in `adminIa`.
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/admin/lib/admin-ia-i18n";
import { tabRouteLoaded } from "discourse/admin/lib/admin-ia-routes";
import {
  adminIaBaseNavSections,
  adminIaChanged,
  adminIaData,
  adminIaUnplacedFeatures,
} from "discourse/admin/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
import PreloadStore from "discourse/lib/preload-store";

let loading;

/**
 * Loads the admin navigation's map, plugins' redirects and each tab's
 * settings (GET /admin/features/registry.json) once, unless an admin page's
 * first load preloaded them. Data already in the PreloadStore (tests) is kept.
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

export function resetAdminFeatures() {
  loading = undefined;
}

// Whether moderators see the feature's Overview: the server decides it with
// the feature's summary.
export function moderatorOverview(itemId) {
  // Read so callers recompute once the staff feature data arrives.
  adminIaData();
  return (
    PreloadStore.get("adminFeatures")?.moderatorOverviews?.includes(itemId) ??
    false
  );
}

// The site setting that switches a feature (or one of its tabs) on and off:
// its `toggleSetting`. Settings a site doesn't have (plugin not installed) are
// skipped at runtime, so a feature only gets a toggle where it can be
// switched.
export function toggleSettingFor(itemId, tabId) {
  const placed = adminIaData().features.find((f) => f.item.id === itemId);
  return tabId
    ? placed?.tabs?.find((tab) => tab.id === tabId)?.toggleSetting
    : placed?.item.toggleSetting;
}

export function allToggleSettings() {
  const settings = adminIaData()
    .features.flatMap(({ item, tabs = [] }) => [item, ...tabs])
    .map((entry) => entry.toggleSetting)
    .filter(Boolean);
  return [...new Set(settings)];
}

// Whether saving these settings turned on a plugin whose pages aren't here, or
// turned off one whose pages are: its code comes and goes with a page load.
export function changesPluginPages(saved) {
  return adminIaData().features.some(({ tabs = [] }) =>
    tabs.some(
      (tab) =>
        (pluginTurned(true, tab, saved) && !tabRouteLoaded(tab)) ||
        (pluginTurned(false, tab, saved) && tab.route && tabRouteLoaded(tab))
    )
  );
}

export function pluginTurned(on, tab, saved) {
  const value =
    saved[PreloadStore.get("adminFeatures")?.pluginSwitches?.[tab.plugin]];
  return value !== undefined && (String(value) === "true") === on;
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

// Features whose section doesn't exist; the sidebar lists their first page
// under "Other pages" so it stays reachable.
export function unplacedFeatureLinks() {
  return adminIaUnplacedFeatures().flatMap(({ item, tabs = [] }) => {
    const tab = tabs.find((t) => t.route || t.href);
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

// The sidebar's sections, with their items (core's that have tabs, and
// plugins'), and the routes and plugins that plugins' features and tabs
// cover, for highlighting and for keeping placed plugins out of "Other
// pages".
export function adminIaNavSections() {
  const features = adminIaData().features;
  return adminIaBaseNavSections().map((navSection) => {
    const section = localizeAdminIaSection(navSection);
    const inSection = features.filter((f) => f.section === section.id);
    const addedItems = inSection
      .filter(({ item }) => item.plugin)
      .map(({ item, tabs }) => ({ ...item, tabs: tabs ?? [] }));
    const addedTabs = inSection
      .filter(({ item }) => !item.plugin)
      .flatMap(({ tabs }) => (tabs ?? []).filter((tab) => tab.plugin));
    const items = section.items.filter(
      (item) => item.shortcut || (!item.empty && item.tabs?.length !== 0)
    );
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
