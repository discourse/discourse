import { service } from "@ember/service";
import { RouteException } from "discourse/controllers/exception";
import DiscourseRoute from "discourse/routes/discourse";

// Pages of the new admin navigation. While the admin_new_navigation upcoming
// change is off for the user their URLs are handled like any URL the app has
// no route for. Admin-only unless a route allows moderators (who then see
// only what they can use).
export default class AdminNewNavigationRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  allowModerators = false;

  get allowed() {
    const user = this.currentUser;
    return Boolean(user?.admin || (this.allowModerators && user?.moderator));
  }

  beforeModel(transition) {
    if (!this.siteSettings.admin_new_navigation) {
      const url = transition.intent.url;
      if (url) {
        return this.router.transitionTo("unknown", url.replace(/^\//, ""));
      }
      throw new RouteException({ status: 404 });
    }
    if (!this.allowed) {
      this.router.replaceWith("admin.dashboard");
    }
  }
}
