import { service } from "@ember/service";
import { setAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
import { RouteException } from "discourse/controllers/exception";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
import DiscourseRoute from "discourse/routes/discourse";

// Pages of the new admin navigation. Not found while the admin_new_navigation
// upcoming change is off for the user. Admin-only unless a route allows
// moderators (who then see only what they can use).
export default class AdminNewNavigationRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  allowModerators = false;

  get allowed() {
    const user = this.currentUser;
    return Boolean(user?.admin || (this.allowModerators && user?.moderator));
  }

  beforeModel() {
    if (!this.siteSettings.admin_new_navigation) {
      throw new RouteException({ status: 404 });
    }
    if (!this.allowed) {
      this.router.replaceWith("admin.dashboard");
      return;
    }
    setAdminIaRouter(this.router);
    return loadAdminFeatureData();
  }
}
