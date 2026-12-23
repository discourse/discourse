import { historyPages } from "discourse/admin/components/admin-history";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { newNavigationSections } from "discourse/admin/lib/sidebar/admin-new-navigation";
import getURL, { withoutPrefix } from "discourse/lib/get-url";

const LIMIT = 6;

// Home, All features and a section's features: the way to a page rather than
// one you were after.
const PAGE_OF_CARDS = /^\/admin(\/features(\/[^/]+)?)?\/?$/;

const pathOf = (url) => url.split(/[?#]/)[0];

const urlOf = (link, router) =>
  link.href ??
  withoutPrefix(router.urlFor(link.route, ...(link.routeModels ?? [])));

// The feature tab a URL opens, wherever its page is; nothing for a page under
// the tab (a report, a user).
function tabKey(url, router, user) {
  const route = router.recognize(getURL(url));
  if (route?.name.startsWith("adminFeatures.item")) {
    const params = { ...route.parent?.params, ...route.params };
    const tab =
      params.tab_id ?? findAdminIaFeature(params.item_id, user)?.tabs[0]?.id;
    return `${params.item_id}/${tab}`;
  }
  const found = route && featureTabForRoute(route);
  return found && !found.detail ? `${found.item.id}/${found.tab.id}` : null;
}

/**
 * The pages in Home's Recent: the ones used most lately that take some
 * finding, so none that the sidebar (a favorite) or Home links to and no pages
 * of cards.
 *
 * @param {Object} options
 * @param {Object} options.adminFeaturesFavorites - The favorites service.
 * @param {Object} options.currentUser
 * @param {Array<string>} options.linked - The admin URLs Home always links to.
 * @param {Object} options.root - Today's root section of the sidebar.
 * @param {Object} options.router
 * @param {Array<Object>} options.visits
 * @returns {Array<Object>} pages for AdminFeatureTile
 */
export function recentOnHome({
  adminFeaturesFavorites,
  currentUser,
  linked,
  root,
  router,
  visits,
}) {
  const sidebar = newNavigationSections(root, {
    adminFeaturesFavorites,
    currentUser,
    router,
  })
    .flatMap((section) => section.links)
    .map((link) => urlOf(link, router));
  const links = [...sidebar, ...linked];
  const urls = new Set(links);
  // A filtered view in Favorites stands for itself only.
  const whole = links.filter((url) => !url.includes("?"));
  const paths = new Set(whole);
  const tabs = new Set(
    whole.map((url) => tabKey(url, router, currentUser)).filter(Boolean)
  );

  const isLinked = (url) =>
    urls.has(url) ||
    paths.has(pathOf(url)) ||
    tabs.has(tabKey(url, router, currentUser));

  const visited = [...new Set(visits.map(({ url }) => url))];
  const recent = new Set(
    visited.filter((url) => !PAGE_OF_CARDS.test(pathOf(url)) && !isLinked(url))
  );
  return historyPages(visits.filter(({ url }) => recent.has(url))).slice(
    0,
    LIMIT
  );
}
