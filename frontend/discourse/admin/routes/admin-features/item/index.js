import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemIndexRoute extends DiscourseRoute {
  @service router;

  beforeModel() {
    const { item } = this.modelFor("adminFeatures.item") ?? {};
    if (item) {
      this.router.replaceWith("adminFeatures.item.tab", item.tabs[0].id);
    }
  }
}
