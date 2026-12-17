import {
  adminIaNavSections,
  unplacedFeatureLinks,
} from "discourse/lib/admin-ia-plugin-features";
import { withoutPrefix } from "discourse/lib/get-url";
import { extractDroppedWebLink } from "discourse/lib/sidebar/link-drop";
import { i18n } from "discourse-i18n";

// Spike: the admin sidebar for the `admin_new_navigation` upcoming change.

const PINNED = [
  ["admin_ia_home", "admin.dashboard", "home", "house"],
  ["admin_ia_dashboard", "adminDashboard", "dashboard", "gauge-high"],
  ["admin_ia_history", "adminHistory", "history", "clock-rotate-left"],
  [
    "admin_ia_recent_changes",
    "adminRecentChanges",
    "recent_changes",
    "list-check",
  ],
  ["admin_review", "review", "review", "flag"],
  ["admin_ia_account", "adminSection.account", "account", "id-card"],
  ["admin_ia_logs", "adminLogs.staffActionLogs", "logs", "scroll"],
  ["admin_ia_reports", "adminReports.index", "reports", "chart-bar"],
];

// Moderators have no Home: /admin stays their dashboard.
const MODERATOR_PINNED = {
  admin_ia_dashboard: "admin.dashboard",
  admin_review: "review",
  admin_ia_logs: "adminLogs.staffActionLogs",
  admin_ia_reports: "adminReports.index",
};

// The fixed links at the top of the sidebar, outside any section.
export function pinnedLinks({ moderator = false } = {}) {
  return PINNED.filter(([name]) => !moderator || MODERATOR_PINNED[name]).map(
    ([name, route, key, icon]) => ({
      name,
      route: moderator ? MODERATOR_PINNED[name] : route,
      text: i18n(`admin.new_navigation.sidebar.${key}`),
      icon,
    })
  );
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
  if (routeInfo?.name === "admin.dashboard") {
    return; // Home
  }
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

// Where `url` ends up when a favorite is dropped before the link at `index`
// (undefined appends). Returns undefined when nothing moves.
export function movedUrls(urls, url, index = urls.length) {
  const from = urls.indexOf(url);
  if (from === -1 || index === from || index === from + 1) {
    return;
  }
  const moved = urls.filter((other) => other !== url);
  moved.splice(index > from ? index - 1 : index, 0, url);
  return moved;
}

// An admin link dragged in from the page, as a favorite.
function droppedAdminPage(link) {
  const url = link && new URL(link.value, window.location.origin);
  const path = url && withoutPrefix(url.pathname);
  if (url?.origin === window.location.origin && /^\/admin(\/|$)/.test(path)) {
    return { url: path + url.search, title: link.name, icon: "link" };
  }
}

function favoritesSection(favorites) {
  return {
    name: "favorites",
    text: i18n("admin.new_navigation.sidebar.favorites"),
    collapsedByDefault: false,
    headerActions: [
      {
        id: "add_favorite_page",
        icon: "star",
        label: "admin.new_navigation.favorite.add_this_page",
      },
    ],
    onLinkMove: ({ value }, index) => {
      const urls = movedUrls(
        favorites.pages.map((page) => page.url),
        value,
        index
      );
      if (urls) {
        favorites.reorder(urls);
      }
    },
    onLinkDrop: (payload) => {
      const page = droppedAdminPage(extractDroppedWebLink(payload));
      if (page) {
        favorites.add(page);
      }
    },
    links: favorites.pages.map((page) => ({
      name: `admin_ia_favorite_${page.url}`,
      href: page.url,
      text: page.title,
      icon: page.icon,
      hoverType: "icon",
      hoverValue: "xmark",
      hoverTitle: i18n("admin.new_navigation.favorite.remove"),
      hoverAction: (event, done) => {
        event.preventDefault();
        favorites.remove(page.url).finally(done);
      },
    })),
  };
}

// Moderators get the same navigation, trimmed to what they can use. Favorites
// (the admin-features-favorites service) are admin-only.
export function newNavigationSections({
  router,
  moderator = false,
  favorites,
  pluginLinks = [],
  extraLinks = [],
}) {
  const otherLinks = moderator
    ? extraLinks.filter((link) => link.moderator)
    : [
        ...unplacedPluginLinks(pluginLinks),
        ...unplacedFeatureLinks(),
        ...extraLinks,
      ];
  const sections = adminIaNavSections().filter(
    (section) => !moderator || section.moderator
  );

  return [
    {
      name: "root",
      hideSectionHeader: true,
      links: pinnedLinks({ moderator }),
    },
    ...(favorites && !moderator ? [favoritesSection(favorites)] : []),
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
        ...sections.map((section) => ({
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
