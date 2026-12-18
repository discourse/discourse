import Route from "@ember/routing/route";
import { service } from "@ember/service";

// Today's list pages live in feature tabs: their routes only send the URL,
// with its query params, to the tab named by `featureTab` (section, item,
// tab).
export default class FeatureTabRedirectRoute extends Route {
  @service router;

  featureTab = [];

  beforeModel(transition) {
    this.router.replaceWith("adminFeatures.item.tab", ...this.featureTab, {
      queryParams: { ...transition.to.queryParams },
    });
  }
}
