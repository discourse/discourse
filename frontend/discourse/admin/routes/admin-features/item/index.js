import { service } from "@ember/service";
import {
  firstTab,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { clearedParams } from "discourse/admin/lib/admin-ia-forms";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemIndexRoute extends DiscourseRoute {
  @service router;

  model() {
    return this.modelFor("adminFeatures.item");
  }

  beforeModel() {
    // One tab is the feature's page: there is nothing to pick from.
    const { item } = this.modelFor("adminFeatures.item") ?? {};
    if (item?.tabs.length !== 1) {
      return;
    }

    const tab = firstTab(item);
    if (opensElsewhere(item, tab) && tab.route) {
      this.router.replaceWith(tab.route, ...(tab.routeModels ?? []));
    } else {
      this.router.replaceWith("adminFeatures.item.tab", tab.id, {
        queryParams: clearedParams(item, tab),
      });
    }
  }
}
