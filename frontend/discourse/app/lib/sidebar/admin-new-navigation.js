import {
  adminIaNavSections,
  unplacedFeatureLinks,
} from "discourse/lib/admin-ia-plugin-features";
import { i18n } from "discourse-i18n";

// Spike: the admin sidebar for the `admin_new_navigation` upcoming change.

// Links an admin can pin; the first ones are pinned until they customize.
export function pinnableLinks() {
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
    {
      name: "admin_ia_users",
      route: "adminUsers",
      text: i18n("admin.new_navigation.sidebar.users"),
      icon: "users",
    },
    {
      name: "admin_ia_groups",
      route: "adminGroups",
      text: i18n("admin.new_navigation.sidebar.groups"),
      icon: "user-group",
    },
    {
      name: "admin_ia_all_settings",
      route: "adminAllSettings",
      text: i18n("admin.new_navigation.sidebar.all_settings"),
      icon: "gear",
    },
    {
      name: "admin_ia_themes",
      route: "adminConfig.customize.themes",
      text: i18n("admin.new_navigation.sidebar.themes"),
      icon: "paintbrush",
    },
    {
      name: "admin_ia_plugins",
      route: "adminPlugins.index",
      text: i18n("admin.new_navigation.sidebar.plugins"),
      icon: "puzzle-piece",
    },
    {
      name: "admin_ia_backups",
      route: "admin.backups",
      text: i18n("admin.new_navigation.sidebar.backups"),
      icon: "box-archive",
    },
  ];
}

export const DEFAULT_PINNED = [
  "admin_ia_home",
  "admin_ia_dashboard",
  "admin_ia_history",
  "admin_ia_recent_changes",
  "admin_review",
  "admin_ia_account",
  "admin_ia_logs",
  "admin_ia_reports",
];

export function pinnedLinks(names = DEFAULT_PINNED) {
  return pinnableLinks().filter((link) => names.includes(link.name));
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
    const section = adminIaNavSections().find((s) => s.routes.includes(name));
    if (section) {
      return section.id;
    }
  }
}

// Plugin admin pages the registry doesn't place yet, so they stay reachable.
export function unplacedPluginLinks(pluginLinks) {
  const placed = new Set(adminIaNavSections().flatMap((s) => s.plugins));
  return pluginLinks.filter(
    (link) => !link.routeModels?.some((id) => placed.has(id))
  );
}

export function newNavigationSections({
  router,
  pinned,
  favorites = [],
  pluginLinks = [],
  extraLinks = [],
}) {
  const otherLinks = [
    ...unplacedPluginLinks(pluginLinks),
    ...unplacedFeatureLinks(),
    ...extraLinks,
  ];

  return [
    {
      name: "root",
      text: i18n("admin.new_navigation.sidebar.pinned"),
      collapsedByDefault: false,
      headerActions: [
        {
          id: "customize_pinned",
          icon: "pencil",
          label: "admin.new_navigation.sidebar.customize_pinned",
        },
      ],
      links: pinnedLinks(pinned),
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
        ...adminIaNavSections().map((section) => ({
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
