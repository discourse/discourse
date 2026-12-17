import { service } from "@ember/service";
import { findAdminIaSection } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesSectionRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  model(params) {
    return findAdminIaSection(params.section_id, this.currentUser);
  }

  afterModel(model) {
    if (!model) {
      this.router.replaceWith("adminFeatures.index");
    }
  }

  titleToken() {
    return this.currentModel?.name;
  }
}
