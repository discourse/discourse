import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { recentPages } from "discourse/lib/admin-features-pages";
import getURL from "discourse/lib/get-url";
import { activePage } from "discourse/lib/sidebar/admin-active-page";
import { newNavigationSections } from "discourse/lib/sidebar/admin-new-navigation";

const LIMIT = 3;

// Home, All features, and the pages of a section's, a group's or a feature's
// cards: the way to a page rather than one you were after.
const PAGE_OF_CARDS = /^\/admin(\/features(\/[^/]+)?)?\/?$/;

const pathOf = (url) => url.split(/[?#]/)[0];

// The feature tab a URL opens, wherever its page is; nothing for a page under
// the tab (a report, a user).
function tabKey(url, router) {
  const { itemId, tabId, detail } = activePage(router.recognize(getURL(url)));
  return tabId && !detail ? `${itemId}/${tabId}` : undefined;
}

// What a feature tab is for; nothing for a page under the tab.
function description(url, user, router) {
  const { itemId, tabId, detail } = activePage(router.recognize(getURL(url)));
  const item = !detail && findAdminIaFeature(itemId, user)?.item;
  const tab = item?.tabs?.find(({ id }) => id === tabId);
  return tab?.description || item?.description;
}

/**
 * The pages in Home's Recent visits, latest first: the ones that take some
 * finding, so none that the sidebar (a favorite) or Home links to and no pages
 * of cards.
 *
 * @param {{ user: Object, visits: Array<Object>, favorites: Object, linked: Array<string>, router: Object }} options
 *   `favorites` is the admin-features-favorites service, `linked` the admin
 *   URLs Home always has a link for
 * @returns {Array<Object>} pages with their `description` and latest visit (`lastAt`)
 */
export function recentOnHome({ user, visits, favorites, linked, router }) {
  const sidebar = newNavigationSections({
    router,
    moderator: !user.admin,
    favorites,
  })
    .flatMap((section) => section.links)
    .map((link) => link.href)
    .filter(Boolean);
  const links = [...sidebar, ...linked];
  const urls = new Set(links);
  // A filtered view in Favorites stands for itself only.
  const whole = links.filter((url) => !url.includes("?"));
  const paths = new Set(whole);
  const tabs = new Set(whole.map((url) => tabKey(url, router)).filter(Boolean));

  const hidden = new Map();
  const isHidden = (url) => {
    if (!hidden.has(url)) {
      const path = pathOf(url);
      hidden.set(
        url,
        PAGE_OF_CARDS.test(path) ||
          urls.has(url) ||
          paths.has(path) ||
          tabs.has(tabKey(url, router))
      );
    }
    return hidden.get(url);
  };

  return recentPages(
    visits.filter(({ url }) => !isHidden(url)),
    { days: 30, limit: Infinity, exclude: ["/admin/history"] }
  )
    .sort((a, b) => b.lastAt - a.lastAt)
    .slice(0, LIMIT)
    .map((page) => ({
      ...page,
      description: description(page.url, user, router),
    }));
}
