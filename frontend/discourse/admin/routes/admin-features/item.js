import { service } from "@ember/service";
import {
  findAdminIaItem,
  findAdminIaSection,
} from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemRoute extends DiscourseRoute {
  @service router;

  model(params) {
    const section = findAdminIaSection(params.section_id);
    const item = findAdminIaItem(params.section_id, params.item_id);
    return section && item ? { section, item } : null;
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
