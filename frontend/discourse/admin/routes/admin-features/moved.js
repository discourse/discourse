import { service } from "@ember/service";
import { movedFeatureTarget } from "discourse/admin/lib/admin-redirects";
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
    const target = movedFeatureTarget(
      url,
      section_id,
      item_id,
      this.currentUser
    );
    target
      ? this.router.replaceWith(target)
      : this.router.replaceWith("adminFeatures.index");
  }
}
