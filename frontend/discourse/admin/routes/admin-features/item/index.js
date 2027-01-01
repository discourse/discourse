import { service } from "@ember/service";
import {
  firstTab,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { clearedQueryParams } from "discourse/admin/lib/admin-ia-forms";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemIndexRoute extends DiscourseRoute {
  @service router;

  beforeModel() {
    const { item } = this.modelFor("adminFeatures.item") ?? {};
    if (!item) {
      return;
    }

    const tab = firstTab(item);
    if (opensElsewhere(item, tab) && tab.route) {
      this.router.replaceWith(tab.route, ...(tab.routeModels ?? []));
    } else {
      this.router.replaceWith("adminFeatures.item.tab", tab.id, {
        queryParams: clearedQueryParams(item, tab),
      });
    }
  }
}
