import { service } from "@ember/service";
import { landingTab } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

// Settings show on the feature's own page. A tool opens on a tab.
export default class AdminFeaturesItemIndexRoute extends DiscourseRoute {
  @service router;

  beforeModel() {
    const { item, page } = this.modelFor("adminFeatures.item") ?? {};
    if (page?.shape === "tool") {
      this.router.replaceWith("adminFeatures.item.tab", landingTab(item).id);
    }
  }

  model() {
    return this.modelFor("adminFeatures.item");
  }
}
