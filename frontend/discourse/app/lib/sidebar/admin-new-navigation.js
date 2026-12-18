import FavoritesEmptyState from "discourse/components/sidebar/admin/favorites-empty-state";
import { localizeAdminIaItem } from "discourse/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/lib/admin-ia-moderation";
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
  [
    "admin_ia_dashboard",
    "adminFeatures.item",
    "dashboard",
    "gauge-high",
    ["analytics", "dashboard"],
  ],
  ["admin_ia_history", "adminHistory", "history", "clock-rotate-left"],
  [
    "admin_ia_recent_changes",
    "adminRecentChanges",
    "recent_changes",
    "list-check",
  ],
  [
    "admin_review",
    "adminFeatures.item",
    "review",
    "flag",
    ["moderation", "review"],
  ],
  ["admin_ia_account", "adminFeatures.item", "account", "id-card"],
  ["admin_ia_reports", "adminReports.index", "reports", "chart-bar"],
];

// Moderators have no Home: /admin stays their dashboard. Their pinned links
// mirror today's moderator sidebar, plus History; `item` is the feature each
// one opens.
const MODERATOR_PINNED = [
  {
    name: "admin_ia_dashboard",
    route: "admin.dashboard",
    key: "dashboard",
    icon: "gauge-high",
    item: "dashboard",
  },
  {
    name: "admin_ia_history",
    route: "adminHistory",
    key: "history",
    icon: "clock-rotate-left",
  },
  {
    name: "admin_review",
    route: "adminFeatures.item",
    routeModels: ["moderation", "review"],
    key: "review",
    icon: "flag",
    item: "review",
  },
  {
    name: "admin_ia_users",
    route: "adminFeatures.item",
    routeModels: ["people", "users"],
    key: "users",
    icon: "users",
    item: "users",
  },
  {
    name: "admin_ia_whats_new",
    route: "admin.whatsNew",
    key: "whats_new",
    icon: "gift",
    item: "updates",
  },
];

// The fixed links at the top of the sidebar, outside any section.
export function pinnedLinks({ moderator = false } = {}) {
  if (moderator) {
    return MODERATOR_PINNED.map(({ name, route, routeModels, key, icon }) => ({
      name,
      route,
      routeModels,
      text: i18n(`admin.new_navigation.sidebar.${key}`),
      icon,
    }));
  }
  return PINNED.map(([name, route, key, icon, routeModels]) => ({
    name,
    route,
    routeModels: name === "admin_ia_account" ? accountModels() : routeModels,
    text: i18n(`admin.new_navigation.sidebar.${key}`),
    icon,
  })).filter((link) => link.routeModels !== null);
}

// Manage account has no core pages; it's pinned only once a (hosting) plugin
// gives the feature tabs.
function accountModels() {
  const section = adminIaNavSections().find((s) =>
    s.items.some((item) => item.id === "manage-account")
  );
  return section ? [section.id, "manage-account"] : null;
}

// A link straight to a feature (a shortcut opens the feature's home).
function featureLink(section, item) {
  return {
    name: `admin_ia_feature_${item.id}`,
    route: "adminFeatures.item",
    routeModels: item.shortcut
      ? [item.canonicalSection, item.canonicalItem]
      : [section.id, item.id],
    text: localizeAdminIaItem(item).name,
    icon: item.icon,
  };
}

// What moderators get under Features. Moderation is their only section, so
// it shows its features directly: its own, then the shortcuts to features
// that live elsewhere (opening their home), minus what's already pinned.
export function moderatorFeatureLinks() {
  const sections = adminIaNavSections().filter((section) => section.moderator);
  const moderation = sections.find((s) => s.id === MODERATION_SECTION);
  const pinned = new Set(MODERATOR_PINNED.map((link) => link.item));

  return [
    ...(moderation?.items ?? [])
      .filter((item) => item.moderator)
      .map((item) => ({ section: moderation, item })),
    ...moderatorShortcuts(sections),
  ]
    .filter(({ item }) => !pinned.has(item.canonicalItem ?? item.id))
    .map(({ section, item }) => featureLink(section, item));
}

// A section link; a section with a single feature links to the feature.
function sectionLink(section, router) {
  const link =
    section.items.length === 1
      ? featureLink(section, section.items[0])
      : {
          route: "adminFeatures.section",
          routeModels: [section.id],
          text: section.name,
          icon: section.icon,
        };
  return {
    ...link,
    name: `admin_ia_section_${section.id}`,
    currentWhen: () => activeSectionId(router.currentRoute) === section.id,
  };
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

  // All settings filtered to a tab belongs to that tab's feature.
  const tabItem =
    routeInfo?.name === "adminAllSettings" &&
    routeInfo.queryParams?.tab?.split("/")[0];
  if (tabItem) {
    const section = adminIaNavSections().find((s) =>
      s.items.some((item) => item.id === tabItem)
    );
    if (section) {
      return section.id;
    }
  }

  for (const name of routeNames(routeInfo)) {
    const section = adminIaNavSections().find((s) => s.routes.includes(name));
    if (section) {
      return section.id;
    }
  }

  // Any other page of a plugin belongs to the section that places it most.
  let plugin;
  for (let route = routeInfo; route && !plugin; route = route.parent) {
    plugin = route.name === "adminPlugins.show" && route.params?.plugin_id;
  }
  if (plugin) {
    const count = (s) => s.plugins.filter((id) => id === plugin).length;
    return adminIaNavSections()
      .filter((s) => count(s))
      .sort((a, b) => count(b) - count(a))[0]?.id;
  }
}

// Plugin admin pages the registry doesn't place yet, so they stay reachable.
export function unplacedPluginLinks(pluginLinks) {
  const placed = new Set(adminIaNavSections().flatMap((s) => s.plugins));
  return pluginLinks.filter(
    (link) => !link.routeModels?.some((id) => placed.has(id))
  );
}

// Links plugins add to today's admin sidebar sections, minus those whose page
// a feature already covers (e.g. the sentiment report, Data Explorer).
export function unplacedExtraLinks(extraLinks) {
  const sections = adminIaNavSections();
  const placed = new Set(sections.flatMap((s) => s.plugins));
  const covered = (name) =>
    sections.some((s) => s.routes.includes(name)) ||
    (name.includes(".") && covered(name.slice(0, name.lastIndexOf("."))));
  return extraLinks.filter(
    (link) =>
      !(link.route && covered(link.route)) &&
      !link.routeModels?.some((id) => placed.has(id))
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
    emptyStateComponent: FavoritesEmptyState,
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

// Moderators get the same navigation, trimmed to what they can use.
export function newNavigationSections({
  router,
  moderator = false,
  favorites,
  pluginLinks = [],
  extraLinks = [],
}) {
  const extras = unplacedExtraLinks(extraLinks);
  const otherLinks = moderator
    ? extras.filter((link) => link.moderator)
    : [
        ...unplacedPluginLinks(pluginLinks),
        ...unplacedFeatureLinks(),
        ...extras,
      ];
  const sections = adminIaNavSections();
  const featureLinks = moderator
    ? moderatorFeatureLinks()
    : [
        {
          name: "admin_ia_all_features",
          route: "adminFeatures.index",
          text: i18n("admin.new_navigation.sidebar.all_features"),
          icon: "table-cells",
        },
        ...sections
          .filter((section) => section.items.length)
          .map((section) => sectionLink(section, router)),
      ];

  return [
    {
      name: "root",
      hideSectionHeader: true,
      links: pinnedLinks({ moderator }),
    },
    ...(favorites ? [favoritesSection(favorites)] : []),
    {
      name: "features",
      text: i18n("admin.new_navigation.sidebar.features"),
      collapsedByDefault: false,
      links: featureLinks,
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
