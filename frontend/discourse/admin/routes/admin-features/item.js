import { service } from "@ember/service";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import {
  featurePath,
  featureRouteModels,
} from "discourse/admin/lib/admin-ia-feature-route";
import {
  findAdminIaItem,
  findAdminIaSection,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import { adminRedirectTarget } from "discourse/admin/lib/admin-redirects";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  model(params, transition) {
    const section = findAdminIaSection(params.section_id, this.currentUser);
    const item = findAdminIaItem(
      params.section_id,
      params.item_id,
      this.currentUser
    );
    if (!item) {
      this.#redirectToHome(params, transition);
    }
    if (!section || !item) {
      return null;
    }
    return {
      section,
      item,
      breadcrumbs: featureBreadcrumbs(section, item, this.currentUser),
    };
  }

  afterModel(model, transition) {
    if (!model && !transition.isAborted) {
      this.router.replaceWith("adminFeatures.index");
    }
  }

  titleToken() {
    return this.currentModel?.item?.name;
  }

  // A feature that moved section (L1) keeps its old URLs: same tab, same
  // query string. One that became a tab (U0) follows the redirect map.
  #redirectToHome(params, transition) {
    const from = `/admin/features/${params.section_id}/${params.item_id}`;
    const url = transition.intent?.url;
    const home = visibleAdminIaSections(this.currentUser).find((s) =>
      s.items.some((item) => item.id === params.item_id && !item.shortcut)
    );
    if (!home) {
      const target = adminRedirectTarget(url ?? from);
      if (target) {
        this.router.replaceWith(target);
      }
      return;
    }
    url?.startsWith(from)
      ? this.router.replaceWith(url.replace(from, featurePath(params.item_id)))
      : this.router.replaceWith(
          "adminFeatures.item",
          ...featureRouteModels(params.item_id, home.id)
        );
  }
}
