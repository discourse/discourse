// Spike: loading the admin navigation the server resolves (core's map with
// the features plugins declare placed in it, see AdminFeatureData), and what
// the sidebar and the registry read from it. Lives in the app bundle so the
// sidebar can render it.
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

let loading;

const KEYS = ["adminIa", "adminFeatures", "adminTabSettings"];

/**
 * Loads the admin navigation and each tab's settings
 * (GET /admin/features/registry.json) once, unless an admin page's first
 * load carried them. Data already in the PreloadStore (tests) is kept.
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

export function resetAdminFeatures() {
  loading = undefined;
  resetAdminIaCore();
}

// Whether moderators see the feature's Overview: the server decides it with
// the feature's summary.
export function moderatorOverview(itemId) {
  // Read so callers recompute once the staff feature data arrives.
  // eslint-disable-next-line no-unused-expressions
  adminIaData.version;
  return (PreloadStore.get("adminFeatures")?.moderatorOverviews ?? []).includes(
    itemId
  );
}

const allItems = () =>
  adminIaCoreSections().flatMap((section) => section.items);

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
  return items
    .flatMap((item) => item.tabs)
    .find((tab) => tab.id === tabId && tab.toggleSetting)?.toggleSetting;
}

// Every setting that switches a feature, a tab or a card (`card_toggles`) on
// and off.
export function allToggleSettings() {
  return [
    ...new Set(
      allItems()
        .flatMap((item) => [item, ...item.tabs])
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

// The sidebar's sections, with their features (core items that only plugins
// give tabs to only when some do), and the routes and plugins they cover,
// for highlighting.
export function adminIaNavSections() {
  return adminIaNavCoreSections().map((navSection) => {
    const section = localizeAdminIaSection(navSection);
    return {
      ...section,
      items: section.items.filter(
        (item) => item.shortcut || (!item.empty && item.tabs?.length !== 0)
      ),
    };
  });
}
