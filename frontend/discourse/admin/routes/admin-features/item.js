import { service } from "@ember/service";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { productTab } from "discourse/admin/lib/admin-ia-destination";
import {
  featurePage,
  findAdminIaItem,
  findAdminIaSection,
} from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import getURL from "discourse/lib/get-url";
import DiscourseURL from "discourse/lib/url";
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

    const page = featurePage(item);
    return {
      section,
      item,
      page,
      breadcrumbs: featureBreadcrumbs(section, item, this.currentUser),
      hasSwitch: Boolean(toggleSettingFor(item.id)),
      hasTabs: page.listTabs.length + (page.settingsTab ? 1 : 0) > 1,
    };
  }

  // A product has no page here yet: it opens its admin page of today.
  afterModel(model) {
    if (!model) {
      this.router.replaceWith("adminFeatures.index");
      return;
    }

    const tab = model.page.shape === "product" && productTab(model.item);
    if (tab?.route) {
      this.router.replaceWith(tab.route, ...(tab.routeModels ?? []));
    } else if (tab) {
      DiscourseURL.routeTo(getURL(tab.href));
    }
  }

  titleToken() {
    return this.currentModel?.item?.name;
  }
}
