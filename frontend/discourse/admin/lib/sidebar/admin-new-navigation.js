// The admin sidebar's entry to the new admin navigation's pages.
import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import {
  featurePageOf,
  featureRouteModels,
} from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaGroups } from "discourse/admin/lib/admin-ia-groups";
import { localizeAdminIaItem } from "discourse/admin/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/admin/lib/admin-ia-moderation";
import {
  adminIaNavSections,
  loadAdminFeatureData,
  unplacedFeatureLinks,
} from "discourse/admin/lib/admin-ia-plugin-features";
import { tabEnabled } from "discourse/admin/lib/admin-ia-registry";
import { adminIaHiddenItems } from "discourse/admin/lib/admin-ia-sections";
import { activeFavoriteUrl } from "discourse/admin/lib/sidebar/admin-active-favorite";
import FavoritesEmptyState from "discourse/components/sidebar/admin/favorites-empty-state";
import { ADMIN_NAV_MAP } from "discourse/lib/sidebar/admin-nav-map";
import { i18n } from "discourse-i18n";

const hasCards = (sections, id) =>
  sections
    .find((s) => s.id === id)
    ?.items.some(
      (item) => !item.shortcut && !adminIaHiddenItems().includes(item.id)
    );

// A tab that opens a route for given models owns it only for those models.
const itemRoutes = (item) =>
  item.routes ??
  (item.tabs ?? [])
    .flatMap((tab) => [
      tab.routeModels ? null : tab.route,
      ...(tab.covers ?? []),
    ])
    .filter(Boolean);

function routeNames(routeInfo) {
  const names = [];
  for (let route = routeInfo; route; route = route.parent) {
    names.push(route.name);
  }
  return names;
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

function featurePageParam(routeInfo, param) {
  for (let route = routeInfo; route; route = route.parent) {
    if (route.name?.startsWith("adminFeatures.") && route.params?.[param]) {
      return route.params[param];
    }
  }
}

// The feature of All settings filtered to one of its tabs, or of the page that
// edits one of its settings.
function settingsItemId(routeInfo) {
  if (routeInfo?.name === "adminAllSettings") {
    return routeInfo.queryParams?.tab?.split("/")[0];
  }
  if (routeInfo?.name === "admin.schema") {
    return featurePageOf(routeInfo)?.itemId;
  }
}

function pluginId(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    if (route.name === "adminPlugins.show" && route.params?.plugin_id) {
      return route.params.plugin_id;
    }
  }
}

/**
 * The feature that owns the current page: the feature of a feature page, or
 * the one whose tabs open today's admin page.
 */
export function activeItemId(routeInfo) {
  if (!routeInfo || routeInfo.name === "admin.dashboard") {
    return; // Home
  }
  const featureItem =
    featurePageParam(routeInfo, "item_id") ?? settingsItemId(routeInfo);
  if (featureItem) {
    return featureItem;
  }

  const items = adminIaNavSections()
    .flatMap((section) => section.items)
    .filter((item) => !item.shortcut);
  // A tab for this page's models (a plugin's report) wins over a feature
  // that only shares the route (Reports).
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

  const plugin = pluginId(routeInfo);
  return plugin && items.find((item) => item.plugin === plugin)?.id;
}

// The section with a tab that opens this page for these models; it wins over
// a section that only shares the route (two features opening the same
// plugin editor for different modules).
function targetedSectionId(sections, routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const section = sections.find((s) =>
      s.routeTargets?.some((tab) => targets(tab, route))
    );
    if (section) {
      return section.id;
    }
  }
}

/**
 * The section that owns the current page: the section of a feature page, or
 * the section whose features cover today's admin page or its plugin.
 */
export function activeSectionId(routeInfo) {
  if (!routeInfo || routeInfo.name === "admin.dashboard") {
    return; // Home
  }
  const featureSection = featurePageParam(routeInfo, "section_id");
  if (featureSection) {
    return featureSection;
  }

  const sections = adminIaNavSections();
  const tabItem = settingsItemId(routeInfo);
  if (tabItem) {
    const section = sections.find((s) =>
      s.items.some((item) => item.id === tabItem)
    );
    if (section) {
      return section.id;
    }
  }

  const targeted = targetedSectionId(sections, routeInfo);
  if (targeted) {
    return targeted;
  }

  for (const name of routeNames(routeInfo)) {
    const section = sections.find((s) => s.routes.includes(name));
    if (section) {
      return section.id;
    }
  }

  // Any other page of a plugin belongs to the section that places it most.
  const plugin = pluginId(routeInfo);
  if (plugin) {
    const count = (s) => s.plugins.filter((id) => id === plugin).length;
    return sections
      .filter((s) => count(s))
      .sort((a, b) => count(b) - count(a))[0]?.id;
  }
}

// Features moderators' root section pins.
const MODERATOR_ROOT_ITEMS = ["dashboard", "review", "users"];

/**
 * Moderators' feature links. Moderation is their only section, so its
 * features are listed directly: its own, then the shortcuts to features
 * living elsewhere (opening their home), minus what the root section links
 * to. Each is lit on any page of its feature.
 */
export function moderatorFeatureLinks(router) {
  const sections = adminIaNavSections().filter((section) => section.moderator);
  const moderation = sections.find((s) => s.id === MODERATION_SECTION);
  const skipped = new Set([...MODERATOR_ROOT_ITEMS, ...adminIaHiddenItems()]);

  return (
    [
      ...(moderation?.items ?? [])
        .filter((item) => item.moderator)
        .map((item) => ({ section: moderation, item })),
      ...moderatorShortcuts(sections),
    ]
      .map(({ section, item }) => ({
        section,
        item,
        id: item.canonicalItem ?? item.id,
      }))
      .filter(({ id }) => !skipped.has(id))
      // Its page isn't there while none of its tabs are
      .filter(({ item }) => !item.tabs?.length || item.tabs.some(tabEnabled))
      .map(({ section, item, id }) => ({
        name: `admin_ia_feature_${item.id}`,
        route: "adminFeatures.item",
        routeModels: item.shortcut
          ? featureRouteModels(item.canonicalItem, item.canonicalSection)
          : featureRouteModels(item.id, section.id),
        text: localizeAdminIaItem(item).name,
        icon: item.icon,
        currentWhen: () => activeItemId(router.currentRoute) === id,
      }))
  );
}

/**
 * The Features section: a link to each group's page of feature cards, lit on
 * the pages of its sections and their features, today's pages included (but
 * not the root section's Dashboard). Moderators get their features directly.
 */
export function featuresSection({ router, moderator = false }) {
  let links;

  if (moderator) {
    links = moderatorFeatureLinks(router);
  } else {
    const sections = adminIaNavSections();
    links = adminIaGroups()
      .map((group) => {
        const section = sections.find((s) => s.id === group.id);
        const ids = group.entries.map((entry) => entry.section);
        if (!section || !ids.some((id) => hasCards(sections, id))) {
          return;
        }
        return {
          name: `admin_ia_section_${section.id}`,
          route: "adminFeatures.section",
          routeModels: [section.id],
          text: section.name,
          icon: section.icon,
          currentWhen: () =>
            ids.includes(activeSectionId(router.currentRoute)) &&
            !adminIaHiddenItems().includes(activeItemId(router.currentRoute)),
        };
      })
      .filter(Boolean);
  }

  return {
    name: "features",
    text: i18n("admin.new_navigation.sidebar.features"),
    collapsedByDefault: false,
    links,
  };
}

/**
 * The Other section: plugin features whose section doesn't exist (admins only)
 * and links plugins add to the root section, so they stay reachable. Undefined
 * when there are none.
 */
export function otherSection({ extraLinks = [], moderator = false } = {}) {
  const links = [...(moderator ? [] : unplacedFeatureLinks()), ...extraLinks];
  if (links.length) {
    return {
      name: "other",
      text: i18n("admin.new_navigation.sidebar.other_pages"),
      links,
    };
  }
}

const DASHBOARD_LINK = {
  name: "admin_dashboard",
  route: "adminDashboard",
  label: "admin.config.dashboard.title",
  description: "admin.config.dashboard.header_description",
  icon: "gauge-high",
  moderator: true,
};

const CORE_ROOT_LINKS = new Set([
  ...ADMIN_NAV_MAP.find((section) => section.name === "root").links.map(
    (link) => link.name
  ),
  "admin_upcoming_changes",
]);

// Manage account has no core pages; it's pinned only once a (hosting) plugin
// gives the feature tabs.
function accountLink() {
  const section = adminIaNavSections().find((s) =>
    s.items.some((item) => item.id === "manage-account")
  );
  const item = section?.items.find((i) => i.id === "manage-account");
  if (item) {
    return {
      name: "admin_ia_account",
      route: "adminFeatures.item",
      routeModels: featureRouteModels(item.id, section.id),
      text: localizeAdminIaItem(item).name,
      icon: item.icon,
    };
  }
}

/**
 * The root section while /admin is Home: the pinned pages. Home (which takes
 * the Updates dot from What's new and Upcoming changes) and the dashboard it
 * used to open, then Account for admins, Review and Users for moderators.
 * Links plugins add to the root go to Other (`pluginRootLinks`). With a
 * `router`, the dashboard's link is lit on its feature tab too, where
 * /admin/dashboard takes admins.
 */
export function pinnedRootSection(root, { moderator = false, router } = {}) {
  const todays = (name) => root.links.find((link) => link.name === name);
  // eslint-disable-next-line no-unused-vars
  const { description, ...home } = todays("admin_home");
  const pins = [
    { ...home, label: "admin.new_navigation.home.title", updatesDot: true },
    router
      ? {
          ...DASHBOARD_LINK,
          currentWhen: () => activeItemId(router.currentRoute) === "dashboard",
        }
      : DASHBOARD_LINK,
    ...(moderator
      ? [todays("admin_review"), todays("admin_users")]
      : [accountLink()]),
  ].filter(Boolean);

  return { ...root, links: pins };
}

/** The links plugins added to today's root section. */
export function pluginRootLinks(root) {
  return root.links.filter((link) => !CORE_ROOT_LINKS.has(link.name));
}

const REVIEW_URL = "/admin/features/moderation/review";
const withoutQuery = (url) => url.split(/[?#]/)[0].replace(/\/queue$/, "");

/**
 * The Favorites section: the pages this staff member starred, in their order,
 * each removable on hover, lit when it's `activeUrl()`. Its header action stars
 * the current page.
 */
export function favoritesSection(favorites, activeUrl) {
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
    links: favorites.pages.map((page) => ({
      name: `admin_ia_favorite_${page.url}`,
      href: page.url,
      text: page.title,
      icon: page.icon,
      currentWhen: () => activeUrl() === page.url,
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

// A page that's in Favorites is lit there, not where else it is.
const unlessFavorite = (section, activeUrl) =>
  section && {
    ...section,
    links: section.links.map((link) => ({
      ...link,
      currentWhen: () =>
        activeUrl()
          ? false
          : typeof link.currentWhen === "function"
            ? link.currentWhen()
            : link.currentWhen,
    })),
  };

/**
 * The new navigation's sections of the admin sidebar: the pinned root, then
 * Favorites, Features and Other.
 *
 * @param {Object} root - Today's root section.
 * @param {Object} options
 * @param {Object} options.adminFeaturesFavorites - The favorites service.
 * @param {Object} options.currentUser
 * @param {Object} options.router
 * @returns {Array<Object>}
 */
export function newNavigationSections(
  root,
  { adminFeaturesFavorites, currentUser, router }
) {
  const moderator = !currentUser.admin;
  const active = createCache(() =>
    activeFavoriteUrl(
      adminFeaturesFavorites.pages,
      router,
      activeSectionId(router.currentRoute)
    )
  );
  const activeUrl = () => getValue(active);
  return [
    unlessFavorite(pinnedRootSection(root, { moderator, router }), activeUrl),
    favoritesSection(adminFeaturesFavorites, activeUrl),
    unlessFavorite(featuresSection({ router, moderator }), activeUrl),
    unlessFavorite(
      otherSection({ extraLinks: pluginRootLinks(root), moderator }),
      activeUrl
    ),
  ].filter(Boolean);
}

/**
 * Puts the new navigation's sections into the admin sidebar's `navMap`, where
 * its root section is.
 *
 * @param {Array} navMap - The sidebar's sections, changed in place.
 * @param {Object} options
 * @param {Object} options.adminFeaturesFavorites - The favorites service.
 * @param {Object} options.currentUser
 * @param {Object} options.router
 */
export function addNewNavigationSections(
  navMap,
  { adminFeaturesFavorites, currentUser, router }
) {
  // Plugin features; the section recomputes when they land.
  loadAdminFeatureData().catch(() => {});
  adminFeaturesFavorites.load();
  const index = navMap.findIndex((section) => section.name === "root");
  navMap.splice(
    index,
    1,
    ...newNavigationSections(navMap[index], {
      adminFeaturesFavorites,
      currentUser,
      router,
    })
  );
}
