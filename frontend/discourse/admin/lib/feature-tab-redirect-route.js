import { service } from "@ember/service";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import DiscourseRoute from "discourse/routes/discourse";

// Today's pages live in feature tabs: their routes only send the URL, with
// its query string, to the tab named by `featureTab` (section, item, tab),
// or else to the tab that covers the route in the registry. Going by URL
// keeps params only the tab's lists read (e.g. a status filter) and opens
// the tab as the URL says, not with filters left from an earlier visit.
export default class FeatureTabRedirectRoute extends DiscourseRoute {
  @service router;

  featureTab = [];

  // For routes with pages no tab shows (a third-party login provider, a
  // category type): open a tab only if it shows this page, not one that
  // covers a parent route.
  ownPageOnly = false;

  // Params the tab reads that today's URL holds elsewhere (e.g. a path
  // segment), added to the query string.
  // eslint-disable-next-line no-unused-vars
  extraQueryParams(transition) {
    return {};
  }

  beforeModel(transition) {
    const featureTab = this.featureTab.length
      ? this.featureTab
      : coveringTab(transition.to, this.ownPageOnly);
    if (!featureTab) {
      return;
    }

    // A visited URL keeps its whole query string, params the route doesn't
    // declare included; a named transition only has the route's params
    // (objects, like staff action log filters, serialized as the route does).
    const query =
      transition.intent?.url?.split("?")[1] ??
      new URLSearchParams(
        Object.entries(transition.to.queryParams ?? {})
          .map(([key, value]) => [
            key,
            value === null || value === undefined || typeof value === "string"
              ? value
              : this.serializeQueryParam(value, key, typeof value),
          ])
          .filter(([, value]) => value !== null && value !== undefined)
      ).toString();
    const params = new URLSearchParams(query);
    for (const [key, value] of Object.entries(
      this.extraQueryParams(transition)
    )) {
      if (value !== null && value !== undefined) {
        params.set(key, value);
      }
    }
    const url = `/admin/features/${featureTab.join("/")}`;
    const search = params.toString();
    this.router.replaceWith(search ? `${url}?${search}` : url);
  }
}

function coveringTab(routeInfo, ownPageOnly) {
  const found = featureTabForRoute(routeInfo);
  if (!found || (ownPageOnly && found.route !== routeInfo)) {
    return;
  }
  return [found.section.id, found.item.id, found.tab.id];
}
