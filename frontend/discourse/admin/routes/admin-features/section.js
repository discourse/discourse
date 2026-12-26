import { service } from "@ember/service";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { featureRouteModels } from "discourse/admin/lib/admin-ia-feature-route";
import { findAdminIaPage } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesSectionRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  model(params) {
    const page = findAdminIaPage(params.section_id, this.currentUser);
    return (
      page && {
        ...page,
        breadcrumbs: featureBreadcrumbs(page, null, this.currentUser),
      }
    );
  }

  // A page with a single card is that card's page.
  afterModel(model) {
    const [item, ...others] = model?.items ?? [];
    if (!model) {
      this.router.replaceWith("adminFeatures.index");
    } else if (item?.sectionCard && !others.length) {
      this.router.replaceWith("adminFeatures.section", item.id);
    } else if (item && !others.length && !item.shortcut) {
      this.router.replaceWith(
        "adminFeatures.item",
        ...featureRouteModels(item.id, model.id)
      );
    }
  }

  titleToken() {
    return this.currentModel?.name;
  }
}
