import { ADMIN_IA_NAV_SECTIONS } from "discourse/lib/admin-ia-sections";
import { i18n } from "discourse-i18n";

// Spike: the admin sidebar for the `admin_new_navigation` upcoming change.

function pinnedLinks() {
  return [
    {
      name: "admin_ia_home",
      route: "adminHome",
      text: i18n("admin.new_navigation.sidebar.home"),
      icon: "house",
    },
    {
      name: "admin_ia_dashboard",
      route: "admin.dashboard",
      text: i18n("admin.new_navigation.sidebar.dashboard"),
      icon: "gauge-high",
    },
    {
      name: "admin_ia_history",
      route: "adminHistory",
      text: i18n("admin.new_navigation.sidebar.history"),
      icon: "clock-rotate-left",
    },
    {
      name: "admin_ia_recent_changes",
      route: "adminRecentChanges",
      text: i18n("admin.new_navigation.sidebar.recent_changes"),
      icon: "list-check",
    },
    {
      name: "admin_review",
      route: "review",
      text: i18n("admin.new_navigation.sidebar.review"),
      icon: "flag",
    },
    {
      name: "admin_ia_account",
      route: "adminSection.account",
      text: i18n("admin.new_navigation.sidebar.account"),
      icon: "id-card",
    },
    {
      name: "admin_ia_logs",
      route: "adminLogs.staffActionLogs",
      text: i18n("admin.new_navigation.sidebar.logs"),
      icon: "scroll",
    },
    {
      name: "admin_ia_reports",
      route: "adminReports.index",
      text: i18n("admin.new_navigation.sidebar.reports"),
      icon: "chart-bar",
    },
  ];
}

function routeNames(routeInfo) {
  const names = [];
  for (let route = routeInfo; route; route = route.parent) {
    names.push(route.name);
  }
  return names;
}

// The section that owns the current page: the section of a features page, or
// the section whose items cover today's admin route.
export function activeSectionId(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    if (route.name?.startsWith("adminFeatures.") && route.params?.section_id) {
      return route.params.section_id;
    }
  }

  for (const name of routeNames(routeInfo)) {
    const section = ADMIN_IA_NAV_SECTIONS.find((s) => s.routes.includes(name));
    if (section) {
      return section.id;
    }
  }
}

// Plugin admin pages the registry doesn't place yet, so they stay reachable.
export function unplacedPluginLinks(pluginLinks) {
  const placed = new Set(ADMIN_IA_NAV_SECTIONS.flatMap((s) => s.plugins));
  return pluginLinks.filter(
    (link) => !link.routeModels?.some((id) => placed.has(id))
  );
}

export function newNavigationSections({
  router,
  favorites = [],
  pluginLinks = [],
  extraLinks = [],
}) {
  const otherLinks = [...unplacedPluginLinks(pluginLinks), ...extraLinks];

  return [
    {
      name: "root",
      text: i18n("admin.new_navigation.sidebar.pinned"),
      collapsedByDefault: false,
      links: pinnedLinks(),
    },
    ...(favorites.length
      ? [
          {
            name: "favorites",
            text: i18n("admin.new_navigation.sidebar.favorites"),
            collapsedByDefault: false,
            links: favorites.map((page) => ({
              name: `admin_ia_favorite_${page.url}`,
              href: page.url,
              text: page.title,
              icon: page.icon,
            })),
          },
        ]
      : []),
    {
      name: "features",
      text: i18n("admin.new_navigation.sidebar.features"),
      collapsedByDefault: false,
      links: [
        {
          name: "admin_ia_all_features",
          route: "adminFeatures.index",
          text: i18n("admin.new_navigation.sidebar.all_features"),
          icon: "table-cells",
        },
        ...ADMIN_IA_NAV_SECTIONS.map((section) => ({
          name: `admin_ia_section_${section.id}`,
          route: "adminFeatures.section",
          routeModels: [section.id],
          text: section.name,
          icon: section.icon,
          currentWhen: () =>
            activeSectionId(router.currentRoute) === section.id,
        })),
      ],
    },
    ...(otherLinks.length
      ? [
          {
            name: "other",
            text: i18n("admin.new_navigation.sidebar.other_pages"),
            links: otherLinks,
          },
        ]
      : []),
  ];
}
