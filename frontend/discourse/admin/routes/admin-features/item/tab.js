import { service } from "@ember/service";
import { ADMIN_IA_SETTINGS } from "discourse/admin/lib/admin-ia-settings";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemTabRoute extends DiscourseRoute {
  @service router;

  model(params) {
    const { section, item } = this.modelFor("adminFeatures.item") ?? {};
    const tab = item?.tabs.find((t) => t.id === params.tab_id);
    if (!tab) {
      return null;
    }

    return {
      key: `${item.id}/${tab.id}`,
      section,
      item,
      tab,
      settings: ADMIN_IA_SETTINGS[`${item.id}/${tab.id}`] ?? {},
    };
  }

  afterModel(model) {
    if (!model) {
      this.router.replaceWith("adminFeatures.item.index");
    }
  }
}
