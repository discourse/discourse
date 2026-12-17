// Spike: features plugins add to the admin IA with `api.addAdminFeature`.
// Lives in the app bundle so the sidebar can place them.
import { localizeAdminIaSection } from "discourse/lib/admin-ia-i18n";
import { ADMIN_IA_NAV_SECTIONS } from "discourse/lib/admin-ia-sections";

let features = [];

export function addAdminFeature({ section, item, tabs }) {
  features.push({
    section,
    item: {
      ...item,
      tabs: tabs.map((tab) => ({
        ...tab,
        hasSettings: Boolean(tab.settings?.length),
      })),
    },
  });
}

export function resetAdminFeatures() {
  features = [];
}

const isPlaced = ({ section }) =>
  ADMIN_IA_NAV_SECTIONS.some((s) => s.id === section);

export function pluginFeatureItems(sectionId) {
  return features
    .filter(({ section }) => section === sectionId)
    .map(({ item }) => item);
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
        text: item.name,
        icon: item.icon,
      };
    });
}

// The sidebar's sections, with the routes and plugins that added features
// cover, for highlighting and for keeping placed plugins out of "Other pages".
export function adminIaNavSections() {
  return ADMIN_IA_NAV_SECTIONS.map((navSection) => {
    const section = localizeAdminIaSection(navSection);
    const items = pluginFeatureItems(section.id);
    if (!items.length) {
      return section;
    }

    return {
      ...section,
      moderator:
        section.moderator ||
        items.some((item) => item.tabs.some((tab) => tab.moderator)),
      routes: [
        ...section.routes,
        ...items.flatMap((item) =>
          item.tabs.map((tab) => tab.route).filter(Boolean)
        ),
      ],
      plugins: [
        ...section.plugins,
        ...items.map((item) => item.plugin).filter(Boolean),
      ],
    };
  });
}
