import { service } from "@ember/service";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import {
  findAdminIaItem,
  findAdminIaSection,
} from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  model(params) {
    const section = findAdminIaSection(params.section_id, this.currentUser);
    const item = findAdminIaItem(
      params.section_id,
      params.item_id,
      this.currentUser
    );
    if (!section || !item) {
      return null;
    }
    return {
      section,
      item,
      breadcrumbs: featureBreadcrumbs(section, item, this.currentUser),
    };
  }

  afterModel(model) {
    if (!model) {
      this.router.replaceWith("adminFeatures.index");
    }
  }

  titleToken() {
    return this.currentModel?.item?.name;
  }
}
