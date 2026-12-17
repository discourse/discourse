// Spike: the admin IA registry, including features plugins added with
// `api.addAdminFeature`.
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { ADMIN_IA_SETTINGS } from "discourse/admin/lib/admin-ia-settings";
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/lib/admin-ia-i18n";
import { pluginFeatureItems } from "discourse/lib/admin-ia-plugin-features";

const sectionName = (id) =>
  localizeAdminIaSection(ADMIN_IA_SECTIONS.find((s) => s.id === id)).name;

export function adminIaSections() {
  return ADMIN_IA_SECTIONS.map((section) => ({
    ...localizeAdminIaSection(section),
    items: [
      ...section.items.map((item) => localizeAdminIaItem(item, sectionName)),
      ...pluginFeatureItems(section.id),
    ],
  }));
}

// What a staff member can use: admins see everything; moderators see only the
// tabs marked `moderator`, and the items and sections that have some.
export function visibleAdminIaSections(user) {
  const sections = adminIaSections();
  if (user?.admin) {
    return sections;
  }

  return sections
    .map((section) => ({
      ...section,
      items: section.items
        .filter((item) => !item.shortcut)
        .map((item) => ({
          ...item,
          tabs: item.tabs.filter((tab) => tab.moderator),
        }))
        .filter((item) => item.tabs.length),
    }))
    .filter((section) => section.items.length);
}

export function findAdminIaSection(id, user = { admin: true }) {
  return visibleAdminIaSections(user).find((section) => section.id === id);
}

export function findAdminIaItem(sectionId, itemId, user = { admin: true }) {
  return findAdminIaSection(sectionId, user)?.items.find(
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
