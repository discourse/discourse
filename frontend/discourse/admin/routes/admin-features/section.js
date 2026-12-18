import { service } from "@ember/service";
import { findAdminIaSection } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesSectionRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  model(params) {
    return findAdminIaSection(params.section_id, this.currentUser);
  }

  // A section with a single feature is that feature.
  afterModel(model) {
    const [item, ...others] = model?.items ?? [];
    if (!model) {
      this.router.replaceWith("adminFeatures.index");
    } else if (item && !others.length && !item.shortcut) {
      this.router.replaceWith("adminFeatures.item", model.id, item.id);
    }
  }

  titleToken() {
    return this.currentModel?.name;
  }
}
