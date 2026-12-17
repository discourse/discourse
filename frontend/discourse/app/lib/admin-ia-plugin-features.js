// Spike: features plugins add to the admin IA with `api.addAdminFeature`.
// Lives in the app bundle so the sidebar can place them.
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/lib/admin-ia-i18n";
import { ADMIN_IA_NAV_SECTIONS } from "discourse/lib/admin-ia-sections";

let features = [];
let featureTabs = [];

// `settings` lists site setting names (shown as common) or is an object of
// levels: `{ common, advanced, legacy }`.
export function settingLevels(settings) {
  return Array.isArray(settings) ? { common: settings } : (settings ?? {});
}

const pluginTab = (tab) => ({
  ...tab,
  hasSettings: Object.values(settingLevels(tab.settings)).some((s) => s.length),
});

export function addAdminFeature({ section, after, item, tabs }) {
  features.push({
    section,
    after,
    item: { ...item, tabs: tabs.map(pluginTab) },
  });
}

// A tab a plugin adds to an existing item, e.g. "Polls" on Writing › Composer.
export function addAdminFeatureTab({ section, item, after, tab }) {
  featureTabs.push({ section, item, after, tab: pluginTab(tab) });
}

export function resetAdminFeatures() {
  features = [];
  featureTabs = [];
}

export function pluginFeatureTabs(itemId) {
  return featureTabs.filter(({ item }) => item === itemId);
}

// The setting a plugin named to switch its feature (or tab) on and off.
export function pluginToggleSetting(itemId, tabId) {
  const item = features.find((f) => f.item.id === itemId)?.item;
  if (!tabId) {
    return item?.toggleSetting;
  }
  const tabs = [
    ...(item?.tabs ?? []),
    ...pluginFeatureTabs(itemId).map(({ tab }) => tab),
  ];
  return tabs.find((tab) => tab.id === tabId)?.toggleSetting;
}

// Inserts `entry` after the entry with id `afterId`, or at the end.
export function insertAfter(list, afterId, entry) {
  const index = list.findIndex((x) => x.id === afterId);
  index === -1 ? list.push(entry) : list.splice(index + 1, 0, entry);
  return list;
}

const isPlaced = ({ section }) =>
  ADMIN_IA_NAV_SECTIONS.some((s) => s.id === section);

export function pluginFeatures(sectionId) {
  return features.filter(({ section }) => section === sectionId);
}

export function pluginFeatureItems(sectionId) {
  return pluginFeatures(sectionId).map(({ item }) => item);
}

// Features whose section doesn't exist; the sidebar lists their first page
// under "Other pages" so it stays reachable.
export function unplacedFeatureLinks() {
  return features
    .filter((feature) => !isPlaced(feature))
    .flatMap(({ item }) => {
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

// The sidebar's sections, with the routes and plugins that added features
// cover, for highlighting and for keeping placed plugins out of "Other pages".
export function adminIaNavSections() {
  return ADMIN_IA_NAV_SECTIONS.map((navSection) => {
    const section = localizeAdminIaSection(navSection);
    const tabs = [
      ...pluginFeatureItems(section.id).flatMap((item) => item.tabs),
      ...featureTabs.filter((t) => t.section === section.id).map((t) => t.tab),
    ];
    if (!tabs.length) {
      return section;
    }

    return {
      ...section,
      moderator: section.moderator || tabs.some((tab) => tab.moderator),
      routes: [
        ...section.routes,
        ...tabs.map((tab) => tab.route).filter(Boolean),
      ],
      plugins: [
        ...section.plugins,
        ...pluginFeatureItems(section.id)
          .map((item) => item.plugin)
          .filter(Boolean),
      ],
    };
  });
}
