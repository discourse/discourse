import {
  ADMIN_IA_SECTIONS,
  findAdminIaSection,
} from "discourse/admin/lib/admin-ia";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesSectionRoute extends DiscourseRoute {
  model(params) {
    return findAdminIaSection(params.section_id) ?? ADMIN_IA_SECTIONS[0];
  }

  titleToken() {
    return this.currentModel?.name;
  }
}
