import { historyPages } from "discourse/admin/components/admin-history";
import { usedFirstTab } from "discourse/admin/lib/admin-ia-destination";
import { featureIdForUrl } from "discourse/admin/lib/admin-ia-feature-route";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import getURL from "discourse/lib/get-url";
import { activePage } from "discourse/lib/sidebar/admin-active-page";
import { newNavigationSections } from "discourse/lib/sidebar/admin-new-navigation";

const LIMIT = 6;

// Home, All features, and the pages of a section's, a group's or a feature's
// cards: the way to a page rather than one you were after.
const PAGE_OF_CARDS = /^\/admin(\/features(\/[^/]+)?)?\/?$/;

const pathOf = (url) => url.split(/[?#]/)[0];

// A page under a feature's tab (a report, a user).
const isDetail = (url, router) =>
  activePage(router.recognize(getURL(url))).detail;

/**
 * The recent pages on Home: the features used most lately, each once whichever
 * of its tabs you were on, and the pages outside them. None that the sidebar (a
 * favorite) or Home links to, and no pages of cards.
 *
 * @param {{ user: Object, visits: Array<Object>, favorites: Object, linked: Array<string>, router: Object, toggles: Object }} options
 *   `favorites` is the admin-features-favorites service, `linked` the admin
 *   URLs Home always has a link for, `toggles` the admin-feature-toggles service
 * @returns {Array<Object>} pages, most used lately first
 */
export function recentOnHome({
  user,
  visits,
  favorites,
  linked,
  router,
  toggles,
}) {
  const sidebar = newNavigationSections({
    router,
    moderator: !user.admin,
    favorites,
  })
    .flatMap((section) => section.links)
    .map((link) => link.href)
    .filter(Boolean);
  const links = [...sidebar, ...linked];

  // The feature a page belongs to, or the page itself without its filters.
  const pages = new Map();
  const pageFor = (url) => {
    if (!pages.has(url)) {
      const id = featureIdForUrl(url, router);
      const item = id && findAdminIaFeature(id, user)?.item;
      const tab = item && usedFirstTab(item, toggles);
      pages.set(
        url,
        tab
          ? {
              url: `/admin/features/${item.id}/${tab.id}`,
              title: item.name,
              icon: item.icon,
            }
          : { url: pathOf(url) }
      );
    }
    return pages.get(url);
  };

  // A filtered view or a page under a tab in Favorites stands for itself only.
  const urls = new Set(links);
  const known = new Set(
    links
      .filter((url) => !url.includes("?") && !isDetail(url, router))
      .map((url) => pageFor(url).url)
  );

  return historyPages(
    visits
      .filter(({ url }) => !PAGE_OF_CARDS.test(pathOf(url)) && !urls.has(url))
      .map((visit) => ({ ...visit, ...pageFor(visit.url) }))
      .filter(({ url }) => !known.has(url))
  ).slice(0, LIMIT);
}
