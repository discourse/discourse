import { service } from "@ember/service";
import { firstTab } from "discourse/admin/lib/admin-ia-destination";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemIndexRoute extends DiscourseRoute {
  @service router;

  beforeModel() {
    const { item } = this.modelFor("adminFeatures.item") ?? {};
    if (item) {
      this.router.replaceWith("adminFeatures.item.tab", firstTab(item).id);
    }
  }
}
