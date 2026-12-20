// Spike: loading the admin navigation the server resolves (core's map with
// the features plugins declare placed in it, see AdminFeatureData), and what
// the sidebar and the registry read from it. Lives in the app bundle so the
// sidebar can render it.
import { localizeAdminIaSection } from "discourse/lib/admin-ia-i18n";
import {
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
