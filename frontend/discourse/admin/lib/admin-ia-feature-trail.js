import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import getURL from "discourse/lib/get-url";

// A page that fails to load (deleted since) becomes the current route without
// ever showing; the page still open is the one at the current URL.
function shownRoute(router) {
  const { currentRoute, currentRouteName, currentURL } = router;
  return currentURL && currentRoute?.name !== currentRouteName
    ? router.recognize(getURL(currentURL))
    : currentRoute;
}

/**
 * The feature owning today's admin page at the current route, with its
 * breadcrumb trail. Nothing while the new admin navigation is off, on the
 * feature pages (they have their own) or when no feature owns the page.
 */
export function currentFeatureTrail({ currentUser, router, siteSettings }) {
  const route = shownRoute(router);
  if (
    !siteSettings.admin_new_navigation ||
    !currentUser?.staff ||
    !route ||
    /^adminFeatures\b/.test(route.name) ||
    route.name === "admin.dashboard"
  ) {
    return;
  }

  const found = featureTabForRoute(route, visibleAdminIaSections(currentUser));
  if (!found) {
    return;
  }
  const crumbs = featureBreadcrumbs(found.section, found.item, currentUser);
  return {
    key: crumbs.map((crumb) => crumb.path).join(),
    crumbs,
    section: found.section,
    item: found.item,
    tab: found.tab,
    // The tab's own page, not a detail page under it.
    ownPage:
      !found.detail &&
      (found.route === route ||
        (route.name.endsWith(".index") && found.route === route.parent)),
  };
}

const tabRoutes = (tab) => [
  tab.route,
  ...(tab.covers ?? []),
  ...(tab.details ?? []),
];

/**
 * The feature owning today's parent page `routeName` and all its child
 * routes, with its breadcrumb trail. The parent's crumbs stay while its
 * children change, so the trail can't follow the current route. Nothing while
 * the new admin navigation is off or when no feature, or several, own them.
 */
export function routeFeatureTrail(routeName, { currentUser, siteSettings }) {
  if (!siteSettings.admin_new_navigation || !currentUser?.staff) {
    return;
  }

  const under = (name) =>
    name === routeName || !!name?.startsWith(`${routeName}.`);
  const owners = visibleAdminIaSections(currentUser).flatMap((section) =>
    section.items
      .filter((item) => item.tabs?.some((tab) => tabRoutes(tab).some(under)))
      .map((item) => ({ section, item }))
  );
  if (owners.length !== 1) {
    return;
  }
  const [{ section, item }] = owners;
  return {
    crumbs: featureBreadcrumbs(section, item, currentUser),
    section,
    item,
  };
}
