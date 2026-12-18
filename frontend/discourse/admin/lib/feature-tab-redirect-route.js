import Route from "@ember/routing/route";
import { service } from "@ember/service";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";

// Today's pages live in feature tabs: their routes only send the URL, with
// its query params, to the tab named by `featureTab` (section, item, tab),
// or else to the tab that covers the route in the registry.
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

    this.router.replaceWith("adminFeatures.item.tab", ...featureTab, {
      queryParams: { ...transition.to.queryParams },
    });
  }
}

function coveringTab(routeInfo) {
  const found = featureTabForRoute(routeInfo);
  return found && [found.section.id, found.item.id, found.tab.id];
}
