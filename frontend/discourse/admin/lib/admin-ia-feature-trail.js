import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";

/**
 * The feature owning today's admin page at the current route, with its
 * breadcrumb trail. Nothing while the new admin navigation is off, on the
 * feature pages (they have their own) or when no feature owns the page.
 */
export function currentFeatureTrail({ currentUser, router, siteSettings }) {
  const route = router.currentRoute;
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
