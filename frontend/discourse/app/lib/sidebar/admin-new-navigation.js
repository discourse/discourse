import FavoritesEmptyState from "discourse/components/sidebar/admin/favorites-empty-state";
import { adminIaGroups } from "discourse/lib/admin-ia-groups";
import { localizeAdminIaItem } from "discourse/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/lib/admin-ia-moderation";
import {
  adminIaNavSections,
  unplacedFeatureLinks,
} from "discourse/lib/admin-ia-plugin-features";
import { ADMIN_IA_HIDDEN_ITEMS } from "discourse/lib/admin-ia-sections";
import { withoutPrefix } from "discourse/lib/get-url";
import { extractDroppedWebLink } from "discourse/lib/sidebar/link-drop";
import { i18n } from "discourse-i18n";

// Spike: the admin sidebar (registry-driven).

// L1 (PM 420271 post 87): Home, Dashboard and Account sit above Favorites;
// then Features (L4, post 97) links to each group of features.
const PINNED = [
  ["admin_ia_home", "admin.dashboard", "home", "house"],
  [
    "admin_ia_dashboard",
    "adminFeatures.item",
    "dashboard",
    "gauge-high",
    ["analytics", "dashboard"],
  ],
  ["admin_ia_account", "adminFeatures.item", "account", "id-card"],
];

// Moderators get Home and the Dashboard too (PM 420271 post 107), then the
// pages today's moderator sidebar pins; `item` is the feature each one opens.
const MODERATOR_PINNED = [
  {
    name: "admin_ia_home",
    route: "admin.dashboard",
    key: "home",
    icon: "house",
  },
  {
    name: "admin_ia_dashboard",
    route: "adminFeatures.item",
    routeModels: ["analytics", "dashboard"],
    key: "dashboard",
    icon: "gauge-high",
    item: "dashboard",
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
    routeModels: ["members", "users"],
    key: "users",
    icon: "users",
    item: "users",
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
// that live elsewhere (opening their home), minus what's already pinned or
// on Home (Updates). Each is highlighted on any page of its feature.
export function moderatorFeatureLinks(router) {
  const sections = adminIaNavSections().filter((section) => section.moderator);
  const moderation = sections.find((s) => s.id === MODERATION_SECTION);
  const pinned = new Set([
    ...MODERATOR_PINNED.map((link) => link.item),
    ...ADMIN_IA_HIDDEN_ITEMS,
  ]);

  return [
    ...(moderation?.items ?? [])
      .filter((item) => item.moderator)
      .map((item) => ({ section: moderation, item })),
    ...moderatorShortcuts(sections),
  ]
    .filter(({ item }) => !pinned.has(item.canonicalItem ?? item.id))
    .map(({ section, item }) => ({
      ...featureLink(section, item),
      currentWhen: () =>
        activeItemId(router.currentRoute) === (item.canonicalItem ?? item.id),
    }));
}

// L4 (PM 420271 post 97): the Features section links to each group's page of
// cards, highlighted on the pages of its sections and their features (but not
// on the pinned ones, e.g. Dashboard).
function featuresSection(router) {
  const sections = adminIaNavSections();
  const links = adminIaGroups()
    .map((group) => {
      const section = sections.find((s) => s.id === group.id);
      const ids = group.entries.map((entry) => entry.section);
      if (!section || !ids.some((id) => hasCards(sections, id))) {
        return;
      }
      return {
        name: `admin_ia_section_${group.id}`,
        route: "adminFeatures.section",
        routeModels: [group.id],
        text: section.name,
        icon: section.icon,
        currentWhen: () =>
          ids.includes(activeSectionId(router.currentRoute)) &&
          !ADMIN_IA_HIDDEN_ITEMS.includes(activeItemId(router.currentRoute)),
      };
    })
    .filter(Boolean);
  return {
    name: "features",
    text: i18n("admin.new_navigation.sidebar.features"),
    collapsedByDefault: false,
    links,
  };
}

const hasCards = (sections, id) =>
  sections
    .find((s) => s.id === id)
    ?.items.some(
      (item) => !item.shortcut && !ADMIN_IA_HIDDEN_ITEMS.includes(item.id)
    );

const itemRoutes = (item) =>
  item.routes ??
  (item.tabs ?? [])
    .flatMap((tab) => [tab.route, ...(tab.covers ?? [])])
    .filter(Boolean);

// The feature that owns the current page: the feature of a features page, or
// the one whose tabs show today's admin route.
export function activeItemId(routeInfo) {
  if (!routeInfo || routeInfo.name === "admin.dashboard") {
    return; // Home
  }
  for (let route = routeInfo; route; route = route.parent) {
    if (route.name?.startsWith("adminFeatures.") && route.params?.item_id) {
      return route.params.item_id;
    }
  }
  const tabItem =
    routeInfo.name === "adminAllSettings" &&
    routeInfo.queryParams?.tab?.split("/")[0];
  if (tabItem) {
    return tabItem;
  }

  const items = adminIaNavSections()
    .flatMap((section) => section.items)
    .filter((item) => !item.shortcut);
  // A tab for this page's models (Sentiment analysis' report) wins over a
  // feature that only shares the route (Reports).
  for (let route = routeInfo; route; route = route.parent) {
    const item = items.find((i) =>
      (i.tabs ?? []).some(
        (tab) => tab.route && tab.routeModels && targets(tab, route)
      )
    );
    if (item) {
      return item.id;
    }
  }
  for (const name of routeNames(routeInfo)) {
    const item = items.find((i) => itemRoutes(i).includes(name));
    if (item) {
      return item.id;
    }
  }

  let plugin;
  for (let route = routeInfo; route && !plugin; route = route.parent) {
    plugin = route.name === "adminPlugins.show" && route.params?.plugin_id;
  }
  return plugin && items.find((item) => item.plugin === plugin)?.id;
}

// A route's dynamic segments with its parents', outermost first.
function routeParams(route) {
  const params = [];
  for (let info = route; info; info = info.parent) {
    params.unshift(...Object.values(info.params ?? {}));
  }
  return params;
}

const targets = (tab, route) =>
  tab.route === route.name &&
  tab.routeModels.join("/") === routeParams(route).join("/");

// The section with a tab that opens this page for these models; it wins
// over a section that only shares the route (Site › Search › AI search and
// AI › Summaries both open an AI module's editor).
function targetedSectionId(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const section = adminIaNavSections().find((s) =>
      s.routeTargets?.some((tab) => targets(tab, route))
    );
    if (section) {
      return section.id;
    }
  }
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

  const targeted = targetedSectionId(routeInfo);
  if (targeted) {
    return targeted;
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

const REVIEW_URL = "/admin/features/moderation/review";
const withoutQuery = (url) => url.split(/[?#]/)[0].replace(/\/queue$/, "");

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
      // Review keeps its pending count as a favorite (seeded for admins).
      reviewCount: withoutQuery(page.url) === REVIEW_URL,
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
  return [
    {
      name: "root",
      hideSectionHeader: true,
      links: pinnedLinks({ moderator }),
    },
    ...(favorites ? [favoritesSection(favorites)] : []),
    ...(moderator
      ? [
          {
            name: "features",
            text: i18n("admin.new_navigation.sidebar.features"),
            collapsedByDefault: false,
            links: moderatorFeatureLinks(router),
          },
        ]
      : [featuresSection(router)]),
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
