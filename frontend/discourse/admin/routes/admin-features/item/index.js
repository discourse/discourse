import { service } from "@ember/service";
import {
  firstTab,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { adminIaForm, clearedParams } from "discourse/admin/lib/admin-ia-forms";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemIndexRoute extends DiscourseRoute {
  @service router;

  beforeModel() {
    // A page of cards has no tabs.
    const { item } = this.modelFor("adminFeatures.item") ?? {};
    if (!item) {
      return;
    }

    const tab = firstTab(item);
    if (opensElsewhere(item, tab) && tab.route) {
      this.router.replaceWith(tab.route, ...(tab.routeModels ?? []));
    } else {
      const { queryParams } = this.controllerFor("adminFeatures.item.tab");
      this.router.replaceWith("adminFeatures.item.tab", tab.id, {
        queryParams: adminIaForm(item, tab)?.startsClean
          ? clearedParams(queryParams)
          : {},
      });
    }
  }
}
