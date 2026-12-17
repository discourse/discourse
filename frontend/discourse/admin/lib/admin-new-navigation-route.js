import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

// Spike: pages of the `admin_new_navigation` upcoming change. Admin-only
// unless a route allows moderators (who then see only what they can use).
export default class AdminNewNavigationRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  allowModerators = false;

  get allowed() {
    const user = this.currentUser;
    return Boolean(
      this.siteSettings.admin_new_navigation &&
      (user?.admin || (this.allowModerators && user?.moderator))
    );
  }

  beforeModel() {
    if (!this.allowed) {
      this.router.replaceWith("admin.dashboard");
    }
  }
}
