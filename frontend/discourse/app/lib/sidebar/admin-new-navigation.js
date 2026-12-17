import { ADMIN_IA_NAV_SECTIONS } from "discourse/lib/admin-ia-sections";

// Spike: the admin sidebar for the `admin_new_navigation` upcoming change.

const PINNED_LINKS = [
  { name: "admin_ia_home", route: "adminHome", text: "Home", icon: "house" },
  {
    name: "admin_ia_dashboard",
    route: "admin.dashboard",
    text: "Dashboard",
    icon: "gauge-high",
  },
  {
    name: "admin_ia_history",
    route: "adminHistory",
    text: "History",
    icon: "clock-rotate-left",
  },
  {
    name: "admin_ia_recent_changes",
    route: "adminRecentChanges",
    text: "Recent changes",
    icon: "list-check",
  },
  { name: "admin_review", route: "review", text: "Review", icon: "flag" },
  {
    name: "admin_ia_account",
    route: "adminSection.account",
    text: "Manage account",
    icon: "id-card",
  },
  {
    name: "admin_ia_logs",
    route: "adminLogs.staffActionLogs",
    text: "Logs & screening",
    icon: "scroll",
  },
  {
    name: "admin_ia_reports",
    route: "adminReports.index",
    text: "Reports",
    icon: "chart-bar",
  },
];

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
      text: "Pinned",
      collapsedByDefault: false,
      links: PINNED_LINKS,
    },
    ...(favorites.length
      ? [
          {
            name: "favorites",
            text: "Favorites",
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
      text: "Features",
      collapsedByDefault: false,
      links: [
        {
          name: "admin_ia_all_features",
          route: "adminFeatures.index",
          text: "All features",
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
      ? [{ name: "other", text: "Other", links: otherLinks }]
      : []),
  ];
}
