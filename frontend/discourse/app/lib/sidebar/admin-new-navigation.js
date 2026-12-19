// The admin sidebar's entry to the new admin navigation's pages.
import FavoritesEmptyState from "discourse/components/sidebar/admin/favorites-empty-state";
import { adminIaGroups } from "discourse/lib/admin-ia-groups";
import { MODERATION_SECTION } from "discourse/lib/admin-ia-moderation";
import { adminIaNavSections } from "discourse/lib/admin-ia-plugin-features";
import { ADMIN_IA_HIDDEN_ITEMS } from "discourse/lib/admin-ia-sections";
import { i18n } from "discourse-i18n";

const hasCards = (sections, id) =>
  sections
    .find((s) => s.id === id)
    ?.items.some(
      (item) => !item.shortcut && !ADMIN_IA_HIDDEN_ITEMS.includes(item.id)
    );

// The section of the feature page being shown.
function activeSectionId(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    if (route.name?.startsWith("adminFeatures.") && route.params?.section_id) {
      return route.params.section_id;
    }
  }
}

function sectionLink(router, section, sectionIds) {
  return {
    name: `admin_ia_section_${section.id}`,
    route: "adminFeatures.section",
    routeModels: [section.id],
    text: section.name,
    icon: section.icon,
    currentWhen: () =>
      sectionIds.includes(activeSectionId(router.currentRoute)),
  };
}

/**
 * The Features section: a link to each group's page of feature cards, lit on
 * the pages of its sections and their features. Moderators get Moderation,
 * their only section.
 */
export function featuresSection({ router, moderator = false }) {
  const sections = adminIaNavSections();
  let links;

  if (moderator) {
    const moderation = sections.find((s) => s.id === MODERATION_SECTION);
    links = moderation
      ? [sectionLink(router, moderation, [MODERATION_SECTION])]
      : [];
  } else {
    links = adminIaGroups()
      .map((group) => {
        const section = sections.find((s) => s.id === group.id);
        const ids = group.entries.map((entry) => entry.section);
        if (section && ids.some((id) => hasCards(sections, id))) {
          return sectionLink(router, section, ids);
        }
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
 * Today's root section while /admin is Home: its first link names Home, and
 * the dashboard it used to open follows it.
 */
export function homeRootSection(root) {
  return {
    ...root,
    links: root.links.flatMap((link) => {
      if (link.name !== "admin_home") {
        return [link];
      }
      // eslint-disable-next-line no-unused-vars
      const { description, ...home } = link;
      return [
        { ...home, label: "admin.new_navigation.home.title" },
        {
          name: "admin_dashboard",
          route: "adminDashboard",
          label: "admin.config.dashboard.title",
          description: "admin.config.dashboard.header_description",
          icon: "gauge-high",
          moderator: true,
        },
      ];
    }),
  };
}

const REVIEW_URL = "/admin/features/moderation/review";
const withoutQuery = (url) => url.split(/[?#]/)[0].replace(/\/queue$/, "");

/**
 * The Favorites section: the pages this staff member starred, in their order,
 * each removable on hover. Its header action stars the current page.
 */
export function favoritesSection(favorites) {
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
