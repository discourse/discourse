import { service } from "@ember/service";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { adminRedirectTarget } from "discourse/admin/lib/admin-redirects";
import DiscourseRoute from "discourse/routes/discourse";

// A feature URL from before features dropped their section segment
// (/admin/features/:section/:item/...) opens the same page, query string
// included; one whose feature is gone follows the redirect map.
export default class AdminFeaturesMovedRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  beforeModel(transition) {
    const { section_id, item_id, rest } = transition.to.params;
    const url =
      transition.intent?.url ??
      `/admin/features/${section_id}/${item_id}/${rest}`;
    const target = findAdminIaFeature(item_id, this.currentUser)
      ? url.replace(`/admin/features/${section_id}/`, "/admin/features/")
      : adminRedirectTarget(url);
    target
      ? this.router.replaceWith(target)
      : this.router.replaceWith("adminFeatures.index");
  }
}
