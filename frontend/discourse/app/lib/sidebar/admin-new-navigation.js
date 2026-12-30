import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import FavoritesEmptyState from "discourse/components/sidebar/admin/favorites-empty-state";
import {
  adminIaGroupParts,
  adminIaGroups,
} from "discourse/lib/admin-ia-groups";
import { localizeAdminIaItem } from "discourse/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/lib/admin-ia-moderation";
import { adminIaNavSections } from "discourse/lib/admin-ia-plugin-features";
import { tabRouteLoaded } from "discourse/lib/admin-ia-routes";
import {
  adminIaCoreSections,
  adminIaHiddenItems,
  adminIaNavSidebar,
  findFeatureIn,
  isOffSectionPage,
  openingTabId,
  tabAvailable,
} from "discourse/lib/admin-ia-sections";
import { withoutPrefix } from "discourse/lib/get-url";
import { activeFavoriteUrl } from "discourse/lib/sidebar/admin-active-favorite";
import {
  activeItemId,
  activePage,
  activeSectionId,
} from "discourse/lib/sidebar/admin-active-page";
import { extractDroppedWebLink } from "discourse/lib/sidebar/link-drop";
import { i18n } from "discourse-i18n";

// Spike: the admin sidebar (registry-driven).

// Home sits above Favorites (seeded with Dashboard and Review); then the
// headings (Customize, Manage) link to pages of cards and features.
// Account (Manage account: plan, subscription and billing) sits right under
// Home (PM 420271 posts 230 and 232); Updates and Support have no link.
const PINNED = [
  { name: "admin_ia_home", key: "home", icon: "house" },
  {
    name: "admin_ia_account",
    key: "account",
    icon: "id-card",
    item: "manage-account",
  },
];

// Moderators get Home and the Dashboard too, then the
// pages today's moderator sidebar pins; `item` is the feature each one opens.
const MODERATOR_PINNED = [
  PINNED[0],
  {
    name: "admin_ia_dashboard",
    key: "dashboard",
    icon: "gauge-high",
    item: "dashboard",
  },
  {
    name: "admin_review",
    key: "review",
    icon: "flag",
    item: "review",
  },
  {
    name: "admin_ia_users",
    key: "users",
    icon: "users",
    item: "users",
  },
];

// A link to a feature's first tab, lit on every page of the feature: the
// feature's own URL is its page of cards. By URL, so the tab opens without
// the filters it was left with.
const opensFeature = (item, router) => ({
  href: ["/admin/features", item.id, item.openingTab ?? openingTabId(item)]
    .filter(Boolean)
    .join("/"),
  currentWhen: () => activeItemId(router.currentRoute) === item.id,
});

// The fixed links at the top of the sidebar, outside any section. Manage
// account has no core pages; Account shows only once a (hosting) plugin gives
// the feature tabs.
export function pinnedLinks({ router, moderator = false } = {}) {
  return (moderator ? MODERATOR_PINNED : PINNED).flatMap(
    ({ name, key, icon, item: itemId }) => {
      const link = {
        name,
        text: i18n(`admin.new_navigation.sidebar.${key}`),
        icon,
      };
      if (!itemId) {
        return [{ ...link, route: "admin.dashboard" }];
      }
      const item =
        findFeatureIn(adminIaNavSections(), itemId)?.item ??
        (moderator && { id: itemId });
      return item ? [{ ...link, ...opensFeature(item, router) }] : [];
    }
  );
}

// A feature's link in the sidebar, without where it goes.
function featureLink(item) {
  return {
    name: `admin_ia_feature_${item.id}`,
    text: localizeAdminIaItem(item).name,
    icon: item.icon,
  };
}

// Whether a feature has a page to open: not while its tabs are switched off or
// its plugin is.
const opens = (tab) => tabRouteLoaded(tab) && tabAvailable(tab);
const hasPage = (item) => !item.tabs?.length || item.tabs.some(opens);

// The same for a card, which can be a shortcut.
function hasCard(item) {
  if (!item.shortcut) {
    return hasPage(item);
  }
  const tabs = findFeatureIn(adminIaCoreSections(), item.canonicalItem)?.item
    .tabs;
  return Boolean(
    item.canonicalTab
      ? tabs?.some((tab) => tab.id === item.canonicalTab && opens(tab))
      : tabs?.some(opens)
  );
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
      .filter(({ item }) => hasPage(item))
      .map(({ item }) => ({
        ...featureLink(item),
        ...opensFeature(
          findFeatureIn(sections, item.canonicalItem ?? item.id)?.item ?? item,
          router
        ),
      }))
  );
}

// Where a card on a group's page leads: a shortcut's card (What's new) to its
// tab. A card that is another section's feature (AI's Spam detection) is
// highlighted there instead.
function cardLink(item, sections, router) {
  const link = featureLink(item);
  if (!item.shortcut) {
    return { ...link, ...opensFeature(item, router) };
  }
  const { canonicalItem, canonicalSection, canonicalTab } = item;
  const feature = findFeatureIn(sections, canonicalItem)?.item;
  const { href, currentWhen } = opensFeature(
    {
      ...feature,
      id: canonicalItem,
      openingTab: canonicalTab ?? feature?.openingTab,
    },
    router
  );
  return {
    ...link,
    href,
    currentWhen: () =>
      !canonicalSection &&
      currentWhen() &&
      (!canonicalTab || activePage(router.currentRoute).tabId === canonicalTab),
  };
}

// A group under its heading: Overview (its page of cards), then a link per
// card, in the page's order. It's current on the pages of its sections and
// their features (but not on ones without a card there, e.g. Support).
function groupSection(router, sections, groupId) {
  const group = adminIaGroups().find((g) => g.id === groupId);
  const section = sections.find((s) => s.id === groupId);
  const cards = group
    ? adminIaGroupParts(group, sections)
        .flatMap((part) => part.items)
        .filter(hasCard)
    : [];
  if (!section || !cards.some((item) => !item.shortcut)) {
    return;
  }
  const ids = group.entries.map((entry) => entry.section);
  const href = `/admin/features/${groupId}`;
  const onPage = () => ids.includes(activeSectionId(router.currentRoute));
  return {
    name: groupId,
    linkName: `admin_ia_section_${groupId}`,
    text: section.name,
    href,
    current: () =>
      onPage() && !isOffSectionPage(activeItemId(router.currentRoute)),
    links: [
      // A group's only feature opens instead of a page of one card.
      ...(cards.length > 1
        ? [
            {
              name: `admin_ia_overview_${groupId}`,
              text: i18n("admin.new_navigation.sidebar.overview"),
              href,
              currentWhen: () => onPage() && !activeItemId(router.currentRoute),
            },
          ]
        : []),
      ...cards.map((item) => cardLink(item, sections, router)),
    ],
  };
}

// The headings below Favorites (Customize, Manage), from
// the `sidebar` of config/admin_features.yml. Empty headings are dropped.
function headingSections(router) {
  const sections = adminIaNavSections();
  return adminIaNavSidebar()
    .map((heading) => ({
      name: heading.id,
      text: i18n(`admin.new_navigation.sidebar.headings.${heading.id}`),
      links: [],
      groups: heading.links
        .map((link) => groupSection(router, sections, link.group))
        .filter(Boolean),
    }))
    .filter((section) => section.groups.length);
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

const REVIEW_URL = "/admin/features/review/queue";
const withoutQuery = (url) => url.split(/[?#]/)[0];

function favoritesSection(favorites, activeUrl) {
  return {
    name: "favorites",
    text: i18n("admin.new_navigation.sidebar.favorites"),
    emptyStateComponent: FavoritesEmptyState,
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
  const active = createCache(() =>
    favorites ? activeFavoriteUrl(favorites.pages, router) : undefined
  );
  const activeUrl = () => getValue(active);
  const prepare = (section) => ({
    ...section,
    links: section.links
      .map(withoutIcon)
      .map((link) =>
        section.name === "favorites" ? link : unlessFavorite(link, activeUrl)
      ),
    groups: section.groups?.map(prepare),
  });
  return sidebarSections({ router, moderator, favorites, activeUrl }).map(
    prepare
  );
}

// A page that's in Favorites is highlighted there, not where else it is.
const unlessFavorite = (link, activeUrl) => ({
  ...link,
  currentWhen: () => (activeUrl() ? false : link.currentWhen?.()),
});

function sidebarSections({ router, moderator, favorites, activeUrl }) {
  return [
    {
      name: "root",
      hideSectionHeader: true,
      links: pinnedLinks({ router, moderator }),
    },
    ...(favorites ? [favoritesSection(favorites, activeUrl)] : []),
    ...(moderator
      ? [
          {
            name: "features",
            text: i18n("admin.new_navigation.sidebar.features"),
            links: moderatorFeatureLinks(router),
          },
        ]
      : headingSections(router)),
  ];
}
