// Spike: the admin IA registry, including features plugins added with
// `api.addAdminFeature`.
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/lib/admin-ia-i18n";
import {
  placeAfter,
  pluginFeatures,
  pluginFeatureTabs,
  settingLevels,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";

const sectionName = (id) =>
  localizeAdminIaSection(ADMIN_IA_SECTIONS.find((s) => s.id === id)).name;

function withPluginTabs(item) {
  const extra = pluginFeatureTabs(item.id);
  if (!extra.length) {
    return item;
  }

  const tabs = placeAfter(
    [...item.tabs],
    extra.map(({ after, tab }) => ({ after, entry: tab }))
  );
  return {
    ...item,
    tabs,
    moderator: item.moderator || extra.some(({ tab }) => tab.moderator),
  };
}

export function adminIaSections() {
  return ADMIN_IA_SECTIONS.map((section) => {
    const items = placeAfter(
      section.items.map((item) => withPluginTabs(item)),
      pluginFeatures(section.id).map(({ after, item }) => ({
        after,
        entry: item,
      }))
    ).filter((item) => item.shortcut || item.tabs.length);

    return {
      ...localizeAdminIaSection(section),
      items: items.map((item) => localizeAdminIaItem(item, sectionName)),
    };
  });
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

// Site settings for a tab, by level: a plugin tab lists its own; core tabs
// come from each setting's `admin_tab` and `admin_level` in site_settings.yml
// (preloaded as `adminTabSettings`).
export function tabSettings(item, tab) {
  if (tab.settings) {
    return settingLevels(tab.settings);
  }
  return PreloadStore.get("adminTabSettings")?.[`${item.id}/${tab.id}`] ?? {};
}
