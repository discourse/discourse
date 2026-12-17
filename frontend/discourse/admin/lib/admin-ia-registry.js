// Spike: the admin IA registry, including features plugins added with
// `api.addAdminFeature`.
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { ADMIN_IA_SETTINGS } from "discourse/admin/lib/admin-ia-settings";
import { pluginFeatureItems } from "discourse/lib/admin-ia-plugin-features";

export function adminIaSections() {
  return ADMIN_IA_SECTIONS.map((section) => {
    const items = pluginFeatureItems(section.id);
    return items.length
      ? { ...section, items: [...section.items, ...items] }
      : section;
  });
}

export function findAdminIaSection(id) {
  return adminIaSections().find((section) => section.id === id);
}

export function findAdminIaItem(sectionId, itemId) {
  return findAdminIaSection(sectionId)?.items.find(
    (item) => item.id === itemId && !item.shortcut
  );
}

// Site settings for a tab, by level. Plugin tabs list theirs as common.
export function tabSettings(item, tab) {
  if (tab.settings) {
    return { common: tab.settings };
  }
  return ADMIN_IA_SETTINGS[`${item.id}/${tab.id}`] ?? {};
}
