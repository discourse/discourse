import Route from "@ember/routing/route";
import { service } from "@ember/service";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";

// Today's pages live in feature tabs: their routes only send the URL, with
// its query string, to the tab named by `featureTab` (section, item, tab),
// or else to the tab that covers the route in the registry. Going by URL
// keeps params only the tab's lists read (e.g. a status filter) and opens
// the tab as the URL says, not with filters left from an earlier visit.
export default class FeatureTabRedirectRoute extends Route {
  @service router;

  featureTab = [];

  beforeModel(transition) {
    const featureTab = this.featureTab.length
      ? this.featureTab
      : coveringTab(transition.to);
    if (!featureTab) {
      return;
    }

    // A visited URL keeps its whole query string, params the route doesn't
    // declare included; a named transition only has the route's params.
    const query =
      transition.intent?.url?.split("?")[1] ??
      new URLSearchParams(
        Object.entries(transition.to.queryParams ?? {}).filter(
          ([, value]) => value !== null && value !== undefined
        )
      ).toString();
    const url = `/admin/features/${featureTab.join("/")}`;
    this.router.replaceWith(query ? `${url}?${query}` : url);
  }
}

function coveringTab(routeInfo) {
  const found = featureTabForRoute(routeInfo);
  return found && [found.section.id, found.item.id, found.tab.id];
}
