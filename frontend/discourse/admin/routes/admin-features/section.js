import {
  adminIaSections,
  findAdminIaSection,
} from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesSectionRoute extends DiscourseRoute {
  model(params) {
    return findAdminIaSection(params.section_id) ?? adminIaSections()[0];
  }

  titleToken() {
    return this.currentModel?.name;
  }
}
