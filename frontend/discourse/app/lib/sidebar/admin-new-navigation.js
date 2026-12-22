import FavoritesEmptyState from "discourse/components/sidebar/admin/favorites-empty-state";
import { adminIaGroups } from "discourse/lib/admin-ia-groups";
import { localizeAdminIaItem } from "discourse/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/lib/admin-ia-moderation";
import { adminIaNavSections } from "discourse/lib/admin-ia-plugin-features";
import {
  adminIaHiddenItems,
  adminIaNavSidebar,
  findFeatureIn,
  settingAllows,
} from "discourse/lib/admin-ia-sections";
import { withoutPrefix } from "discourse/lib/get-url";
import { extractDroppedWebLink } from "discourse/lib/sidebar/link-drop";
import { i18n } from "discourse-i18n";

// Spike: the admin sidebar (registry-driven).

// Home sits above Favorites (seeded with Dashboard and Review); then the
// headings (Community, Management…) link to pages of cards and features.
// Account (Manage account: plan, subscription and billing) sits right under
// Home (PM 420271 posts 230 and 232); Updates and Support are on Home only.
const PINNED = [
  ["admin_ia_home", "admin.dashboard", "home", "house"],
  ["admin_ia_account", "adminFeatures.item", "account", "id-card"],
];

// Moderators get Home and the Dashboard too, then the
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
    routeModels: ["dashboard"],
    key: "dashboard",
    icon: "gauge-high",
    item: "dashboard",
  },
  {
    name: "admin_review",
    route: "adminFeatures.item",
    routeModels: ["review"],
    key: "review",
    icon: "flag",
    item: "review",
  },
  {
    name: "admin_ia_users",
    route: "adminFeatures.item",
    routeModels: ["users"],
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

// Manage account has no core pages; Account shows only once a (hosting)
// plugin gives the feature tabs.
function accountModels() {
  return findFeatureIn(adminIaNavSections(), "manage-account")
    ? ["manage-account"]
    : null;
}

// A link straight to a feature (a shortcut opens the feature's home).
function featureLink(item) {
  return {
    name: `admin_ia_feature_${item.id}`,
    route: "adminFeatures.item",
    routeModels: [item.shortcut ? item.canonicalItem : item.id],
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
    ...adminIaHiddenItems(),
  ]);

  return (
    [
      ...(moderation?.items ?? [])
        .filter((item) => item.moderator)
        .map((item) => ({ section: moderation, item })),
      ...moderatorShortcuts(sections),
    ]
      .filter(({ item }) => !pinned.has(item.canonicalItem ?? item.id))
      // A feature whose tabs are all switched off has no page
      .filter(({ item }) => !item.tabs?.length || item.tabs.some(settingAllows))
      .map(({ item }) => ({
        ...featureLink(item),
        currentWhen: () =>
          activeItemId(router.currentRoute) === (item.canonicalItem ?? item.id),
      }))
  );
}

// A link to a group's page of cards, highlighted on the pages of its
// sections and their features (but not on hidden ones, e.g. Updates).
function groupLink(router, sections, groupId) {
  const group = adminIaGroups().find((g) => g.id === groupId);
  const section = sections.find((s) => s.id === groupId);
  const ids = group?.entries.map((entry) => entry.section) ?? [];
  if (!section || !ids.some((id) => hasCards(sections, id))) {
    return;
  }
  return {
    name: `admin_ia_section_${groupId}`,
    route: "adminFeatures.item",
    routeModels: [groupId],
    text: section.name,
    icon: section.icon,
    currentWhen: () =>
      ids.includes(activeSectionId(router.currentRoute)) &&
      !adminIaHiddenItems().includes(activeItemId(router.currentRoute)) &&
      !directItemIds().includes(activeItemId(router.currentRoute)),
  };
}

// Features the sidebar links to directly (Search, Workflows, Security…):
// their pages highlight that link, not their section's.
const directItemIds = () =>
  adminIaNavSidebar().flatMap((heading) =>
    heading.links.map((link) => link.item).filter(Boolean)
  );

// A link straight to a feature this admin can use (installed and visible).
function directFeatureLink(router, sections, itemId) {
  const feature = findFeatureIn(sections, itemId);
  if (!feature) {
    return;
  }
  return {
    ...featureLink(feature.item),
    currentWhen: () => activeItemId(router.currentRoute) === itemId,
  };
}

// The headings below Favorites (Community, Management, Site, Admin), from
// the `sidebar` of config/admin_features.yml. Empty headings are dropped.
function headingSections(router) {
  const sections = adminIaNavSections();
  return adminIaNavSidebar()
    .map((heading) => ({
      name: heading.id,
      text: i18n(`admin.new_navigation.sidebar.headings.${heading.id}`),
      collapsedByDefault: false,
      links: heading.links
        .map((link) =>
          link.group
            ? groupLink(router, sections, link.group)
            : directFeatureLink(router, sections, link.item)
        )
        .filter(Boolean),
    }))
    .filter((section) => section.links.length);
}

const hasCards = (sections, id) =>
  sections
    .find((s) => s.id === id)
    ?.items.some(
      (item) => !item.shortcut && !adminIaHiddenItems().includes(item.id)
    );

const itemRoutes = (item) =>
  item.routes ??
  (item.tabs ?? [])
    .flatMap((tab) => [tab.route, ...(tab.covers ?? [])])
    .filter(Boolean);

// On a features page, the feature it shows and its section, or the section
// (or group) whose page of cards it is: their ids don't clash.
function featuresPage(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const id =
      route.name?.startsWith("adminFeatures.") && route.params?.item_id;
    if (id) {
      const feature = findFeatureIn(adminIaNavSections(), id);
      return feature
        ? { itemId: id, sectionId: feature.section.id }
        : { sectionId: id };
    }
  }
}

// The feature that owns the current page: the feature of a features page, or
// the one whose tabs show today's admin route.
export function activeItemId(routeInfo) {
  if (!routeInfo || routeInfo.name === "admin.dashboard") {
    return; // Home
  }
  const page = featuresPage(routeInfo);
  if (page) {
    return page.itemId;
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
      [...(i.tabs ?? []), ...(i.routeTargets ?? [])].some(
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
  const page = featuresPage(routeInfo);
  if (page) {
    return page.sectionId;
  }

  // All settings filtered to a tab belongs to that tab's feature.
  const tabItem =
    routeInfo?.name === "adminAllSettings" &&
    routeInfo.queryParams?.tab?.split("/")[0];
  if (tabItem) {
    const feature = findFeatureIn(adminIaNavSections(), tabItem);
    if (feature) {
      return feature.section.id;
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

const REVIEW_URL = "/admin/features/review";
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

// The sidebar's links are text only; the icons stay on the pages (PM 420271
// post 220).
const withoutIcon = (link) =>
  Object.fromEntries(Object.entries(link).filter(([key]) => key !== "icon"));

// Moderators get the same navigation, trimmed to what they can use.
export function newNavigationSections({
  router,
  moderator = false,
  favorites,
}) {
  return sidebarSections({ router, moderator, favorites }).map((section) => ({
    ...section,
    links: section.links.map(withoutIcon),
  }));
}

function sidebarSections({ router, moderator, favorites }) {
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
      : headingSections(router)),
  ];
}
